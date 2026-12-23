#!/usr/bin/env bash
# probe for version-fox/vfox#1057: the shipped PowerShell completion script registers its completer under its own file name
# needs: pwsh
#
# The completion script is embedded as it is at main 61aac246 (completions/powershell_autocomplete.ps1). To try another
# version of it, set PROBE_COMPLETION_FILE to its path.
. "${PROBE_LIB:?run this through probe/run-probes.sh}"
newcase demo
export POWERSHELL_UPDATECHECK=Off POWERSHELL_TELEMETRY_OPTOUT=1 DOTNET_CLI_TELEMETRY_OPTOUT=1
# vfox answers "name:description" when SHELL ends in zsh (see the last section); everything before it runs with bash.
export SHELL=/bin/bash
cd "$CASE" || exit 1

if [ -n "${PROBE_COMPLETION_FILE:-}" ]; then
  cp "$PROBE_COMPLETION_FILE" powershell_autocomplete.ps1
else
  cat >powershell_autocomplete.ps1 <<'PS1'
<#
 Copyright 2026 Han Li and contributors

 Licensed under the Apache License, Version 2.0 (the "License");
 you may not use this file except in compliance with the License.
 You may obtain a copy of the License at

     http://www.apache.org/licenses/LICENSE-2.0

 Unless required by applicable law or agreed to in writing, software
 distributed under the License is distributed on an "AS IS" BASIS,
 WITHOUT WARRANTIES OR CONDITIONS OF ANY KIND, either express or implied.
 See the License for the specific language governing permissions and
 limitations under the License.
#>

# A native completer gets the word, the command line and the cursor, in that order,
# so $wordToComplete below holds the whole command line, which runs again with the
# completion flag. $commandName and $cursorPosition only keep the positions.
[Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSReviewUnusedParameter', '')]
[Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSAvoidUsingInvokeExpression', '')]
param()

$fn = $($MyInvocation.MyCommand.Name)
$name = $fn -replace "(.*)\.ps1$", '$1'
Register-ArgumentCompleter -Native -CommandName $name -ScriptBlock {
    param($commandName, $wordToComplete, $cursorPosition)
    $other = "$wordToComplete --generate-shell-completion"
    Invoke-Expression $other | ForEach-Object {
        [System.Management.Automation.CompletionResult]::new($_, $_, 'ParameterValue', $_)
    }
}
PS1
fi

# common.ps1: the Complete function of "To reproduce" in the issue (what Tab would offer, the way PowerShell computes it),
# and the names the native completers are registered under (PowerShell has no public cmdlet for that).
cat >common.ps1 <<'PS1'
function Complete([string]$line) {
    $r = [System.Management.Automation.CommandCompletion]::CompleteInput($line, $line.Length, $null)
    ($r.CompletionMatches | ForEach-Object { $_.CompletionText }) -join ' '
}
function Get-Registered {
    try {
        $flags = [Reflection.BindingFlags]'NonPublic,Instance'
        $context = $ExecutionContext.GetType().GetField('_context', $flags).GetValue($ExecutionContext)
        $completers = $context.GetType().GetProperty('NativeArgumentCompleters', $flags).GetValue($context)
        ($completers.Keys | Sort-Object) -join ','
    } catch {
        "<unavailable: $($_.Exception.GetType().Name)>"
    }
}
PS1

# 1 and 2: the shipped file, loaded by a line in $PROFILE (dot-sourced; the file keeps its name).
cat >shipped.ps1 <<'PS1'
. (Join-Path $PSScriptRoot 'common.ps1')
'--- $PROFILE content:'
'. <path>/powershell_autocomplete.ps1'
. (Join-Path $PSScriptRoot 'powershell_autocomplete.ps1')
"vfox use --g<Tab>      ->  [$(Complete 'vfox use --g')]"
"vfox add --a<Tab>      ->  [$(Complete 'vfox add --a')]"
"vfox ins<Tab>          ->  [$(Complete 'vfox ins')]"
'--- a command named like the file (here a function that calls vfox), the name the completer was registered for:'
function powershell_autocomplete { vfox @args }
"powershell_autocomplete use --g<Tab>  ->  [$(Complete 'powershell_autocomplete use --g')]"
"registered completers: [$(Get-Registered)]"
PS1

# 3: the same file copied to vfox.ps1 and dot-sourced.
cat >renamed.ps1 <<'PS1'
. (Join-Path $PSScriptRoot 'common.ps1')
Copy-Item (Join-Path $PSScriptRoot 'powershell_autocomplete.ps1') (Join-Path $PSScriptRoot 'vfox.ps1')
. (Join-Path $PSScriptRoot 'vfox.ps1')
"vfox use --g<Tab>      ->  [$(Complete 'vfox use --g')]"
"vfox add --a<Tab>      ->  [$(Complete 'vfox add --a')]"
"vfox ins<Tab>          ->  [$(Complete 'vfox ins')]"
PS1

# 4: which name a copy of the file registers, for three file names.
cat >registered.ps1 <<'PS1'
param([string]$FileName)
. (Join-Path $PSScriptRoot 'common.ps1')
$copy = Join-Path $PSScriptRoot $FileName
if ($FileName -ne 'powershell_autocomplete.ps1') {
    Copy-Item (Join-Path $PSScriptRoot 'powershell_autocomplete.ps1') $copy
}
. $copy
"file name $FileName  ->  completer registered for command '$(Get-Registered)'"
PS1

# 5: the call operator instead of dot-sourcing.
cat >calloperator.ps1 <<'PS1'
. (Join-Path $PSScriptRoot 'common.ps1')
'--- $PROFILE content:'
'& <path>/powershell_autocomplete.ps1'
& (Join-Path $PSScriptRoot 'powershell_autocomplete.ps1')
"vfox use --g<Tab>      ->  [$(Complete 'vfox use --g')]"
PS1

# 6 and 7: what the issue leaves open or does not mention, on the copy that is registered for vfox.
cat >extras.ps1 <<'PS1'
. (Join-Path $PSScriptRoot 'common.ps1')
Copy-Item (Join-Path $PSScriptRoot 'powershell_autocomplete.ps1') (Join-Path $PSScriptRoot 'vfox.ps1')
. (Join-Path $PSScriptRoot 'vfox.ps1')
'--- a completer registered as vfox also answers a typed vfox.exe (a function named vfox.exe stands in for the program):'
function vfox.exe { vfox @args }
"vfox.exe use --g<Tab>  ->  [$(Complete 'vfox.exe use --g')]"
'--- what a prefix filter on the typed word keeps of the candidates for "vfox ins":'
$all = @((Complete 'vfox ins') -split ' ')
"candidates offered: $($all.Count)"
"candidates that start with 'ins': [$(($all | Where-Object { $_ -like 'ins*' }) -join ' ')]"
"candidates that start with 'in':  [$(($all | Where-Object { $_ -like 'in*' }) -join ' ')]"
'--- SHELL=/bin/zsh in the environment of pwsh (the login shell of a default macOS account):'
$env:SHELL = '/bin/zsh'
"vfox use --g<Tab>      ->  [$(Complete 'vfox use --g')]"
"vfox add --a<Tab>      ->  [$(Complete 'vfox add --a')]"
PS1

PWSH="pwsh -NoLogo -NoProfile -NonInteractive -File"

section "versions"
show vfox --version
show pwsh --version

section "1 and 2. the shipped file, dot-sourced from \$PROFILE (the name stays powershell_autocomplete.ps1)"
show $PWSH shipped.ps1

section "3. the same file copied to vfox.ps1 and dot-sourced"
show $PWSH renamed.ps1

section "4. the registration line, for three file names"
awk 'NR >= 24 && NR <= 26 { print "powershell_autocomplete.ps1:" NR ": " $0 }' powershell_autocomplete.ps1
for f in powershell_autocomplete.ps1 vfox.ps1 vfox-completion.ps1; do
  $PWSH registered.ps1 "$f"
done

section "5. with the call operator in \$PROFILE instead"
show $PWSH calloperator.ps1

section "6 and 7. a typed vfox.exe, a prefix filter, and SHELL=zsh"
show $PWSH extras.ps1
