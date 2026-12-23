#!/usr/bin/env bash
# probe for version-fox/vfox#1115: the PowerShell completion script runs the command line with Invoke-Expression
# needs: pwsh
#
# The completion script is embedded as it is at main 61aac246 (completions/powershell_autocomplete.ps1). To try another
# version of it (for example one that fixes the issue), set PROBE_COMPLETION_FILE to its path.
. "${PROBE_LIB:?run this through probe/run-probes.sh}"
newcase demo
export POWERSHELL_UPDATECHECK=Off POWERSHELL_TELEMETRY_OPTOUT=1 DOTNET_CLI_TELEMETRY_OPTOUT=1
# vfox prints "name:description" when SHELL ends in zsh (see the last section); everything before it runs as under bash.
export SHELL=/bin/bash

mkdir -p completions
if [ -n "${PROBE_COMPLETION_FILE:-}" ]; then
  cp "$PROBE_COMPLETION_FILE" completions/powershell_autocomplete.ps1
else
  cat >completions/powershell_autocomplete.ps1 <<'PS1'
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

# What Tab would offer, the way PowerShell computes it.
cat >common.ps1 <<'PS1'
function Complete([string]$line) {
    $r = [System.Management.Automation.CommandCompletion]::CompleteInput($line, $line.Length, $null)
    ($r.CompletionMatches | ForEach-Object { $_.CompletionText }) -join ' '
}
PS1

# Section 1: what PowerShell hands to a native completer.
cat >receives.ps1 <<'PS1'
Register-ArgumentCompleter -Native -CommandName probe -ScriptBlock {
    param($a, $b, $c)
    [Console]::WriteLine("1st: $($a.GetType().Name) '$a'")
    [Console]::WriteLine("2nd: $($b.GetType().Name) '$b'")
    [Console]::WriteLine("3rd: $($c.GetType().Name) $c")
}
$line = 'probe use $(Get-Date -Format yyyy) --g'
"line typed: $line"
$null = [System.Management.Automation.CommandCompletion]::CompleteInput($line, $line.Length, $null)
PS1

# The commands of "To reproduce" in the issue, as written.
cat >repro.ps1 <<'PS1'
Copy-Item completions/powershell_autocomplete.ps1 vfox.ps1; . ./vfox.ps1
$line = 'vfox use $(New-Item -ItemType File ./evaluated.txt) --g'
Test-Path ./evaluated.txt        # False
$null = [System.Management.Automation.CommandCompletion]::CompleteInput($line, $line.Length, $null)
Test-Path ./evaluated.txt        # True
PS1

# The same line with no completer for vfox at all: does PowerShell itself evaluate the subexpression?
cat >control.ps1 <<'PS1'
. ./common.ps1
$line = 'vfox use $(New-Item -ItemType File ./evaluated.txt) --g'
"before: ./evaluated.txt exists = $(Test-Path ./evaluated.txt)"
"candidates: [$(Complete $line)]"
"after:  ./evaluated.txt exists = $(Test-Path ./evaluated.txt)"
PS1

# Cases for one script (param -Script): ordinary completion, the subexpression, quoted words, a quoted program path.
cat >cases.ps1 <<'PS1'
param([string]$Script)
. ./common.ps1
. $Script
Remove-Item ./evaluated.txt -ErrorAction SilentlyContinue
$all = @((Complete 'vfox ') -split ' ' | Where-Object { $_ })
"vfox use --g<Tab>  ->  [$(Complete 'vfox use --g')]"
"vfox <Tab>         ->  $($all.Count) candidates, the first four: [$(($all | Select-Object -First 4) -join ' ')]"
$line = 'vfox use $(New-Item -ItemType File ./evaluated.txt) --g'
"line:   $line"
"before: ./evaluated.txt exists = $(Test-Path ./evaluated.txt)"
"vfox use `$(...) --g<Tab>  ->  [$(Complete $line)]"
"after:  ./evaluated.txt exists = $(Test-Path ./evaluated.txt)"
Remove-Item ./evaluated.txt -ErrorAction SilentlyContinue

# What reaches vfox for a quoted word: a function named vfox stands in for the program and prints what it is given.
$real = (Get-Command vfox -CommandType Application | Select-Object -First 1).Source
function vfox { $global:Seen = @($args); & $real @args }
function Show([string]$line, [switch]$Log) {
    $global:Seen = $null
    $c = Complete $line
    "line: $line"
    "  candidates: [$c]"
    if ($Log) {
        if ($null -eq $global:Seen) { '  vfox was not called' } else { '  vfox got: ' + (($global:Seen | ForEach-Object { "[$_]" }) -join ' ') }
    }
}
Show "vfox info 'sdk with spaces' --f" -Log
Show 'vfox info "sdk with spaces" --f' -Log
Remove-Item function:vfox

# A program path in quotes, because it holds a space.
$exe = if ($IsWindows) { 'vfox.exe' } else { 'vfox' }
Show "& './dir with space/$exe' use --g"
PS1

# Section "ordinary completion" of a script under SHELL=/bin/zsh.
cat >zsh.ps1 <<'PS1'
param([string]$Script)
. ./common.ps1
. $Script
"SHELL=$env:SHELL"
"vfox use --g<Tab>  ->  [$(Complete 'vfox use --g')]"
PS1

# Two copies of the script with the completer body replaced, as the issue suggests (the file keeps the name vfox.ps1,
# so the header and the registration are those of the shipped file).
mkdir -p fixA fixB "dir with space"
if [ -f "$PROBE_VFOX_DIR/vfox.exe" ]; then
  cp "$PROBE_VFOX_DIR/vfox.exe" "dir with space/"
else
  cp "$PROBE_VFOX_DIR/vfox" "dir with space/"
fi
awk '/^Register-ArgumentCompleter/ { exit } { print }' completions/powershell_autocomplete.ps1 >fixA/vfox.ps1
cp fixA/vfox.ps1 fixB/vfox.ps1
cat >>fixA/vfox.ps1 <<'PS1'
Register-ArgumentCompleter -Native -CommandName vfox -ScriptBlock {
    param($wordToComplete, $commandAst, $cursorPosition)
    $words = @($commandAst.CommandElements | ForEach-Object { $_.Extent.Text })
    $rest = @($words | Select-Object -Skip 1)
    & $words[0] @rest --generate-shell-completion | ForEach-Object {
        [System.Management.Automation.CompletionResult]::new($_, $_, 'ParameterValue', $_)
    }
}
PS1
cat >>fixB/vfox.ps1 <<'PS1'
Register-ArgumentCompleter -Native -CommandName vfox -ScriptBlock {
    param($wordToComplete, $commandAst, $cursorPosition)
    $words = @($commandAst.CommandElements | ForEach-Object {
        if ($_ -is [System.Management.Automation.Language.StringConstantExpressionAst]) { $_.Value } else { $_.Extent.Text }
    })
    $rest = @($words | Select-Object -Skip 1)
    & $words[0] @rest --generate-shell-completion | ForEach-Object {
        [System.Management.Automation.CompletionResult]::new($_, $_, 'ParameterValue', $_)
    }
}
PS1

PWSH="pwsh -NoLogo -NoProfile -NonInteractive -File"

section "versions"
show vfox --version
show pwsh --version

section "1. what a native completer receives (a probe registered for a command called probe)"
show $PWSH receives.ps1

section "2 and 3. the shipped script, copied to vfox.ps1 (the file name it registers the completer under) and dot-sourced; then a subexpression on the line and Tab (CompleteInput is what PSReadLine calls); nothing is submitted with Enter"
cp completions/powershell_autocomplete.ps1 vfox.ps1
show $PWSH cases.ps1 -Script ./vfox.ps1

section "4. the commands of To reproduce, as written"
cat repro.ps1
rm -f evaluated.txt
show $PWSH repro.ps1
rm -f evaluated.txt

section "5. control: the same line with no completer registered for vfox"
show $PWSH control.ps1
rm -f evaluated.txt

section "6. the change the issue suggests, on a copy of the script (the text of every element)"
awk '/^Register-ArgumentCompleter/ { p = 1 } p' fixA/vfox.ps1
show $PWSH cases.ps1 -Script ./fixA/vfox.ps1

section "7. the same, with the value of a constant string instead of its text (the comment on the issue)"
awk '/^Register-ArgumentCompleter/ { p = 1 } p' fixB/vfox.ps1
show $PWSH cases.ps1 -Script ./fixB/vfox.ps1

section "8. SHELL=/bin/zsh (the login shell of a default macOS account) in the environment of pwsh: shipped script, then change 6"
show env SHELL=/bin/zsh $PWSH zsh.ps1 -Script ./vfox.ps1
show env SHELL=/bin/zsh $PWSH zsh.ps1 -Script ./fixA/vfox.ps1
