# how often does one prompt run `vfox env`? A stand-in for vfox prints an export that counts its runs.
param($Root, $Who, $Stub, $Style)
$act = (& "vfox-$Who" activate pwsh | Out-String)
$self = [regex]::Match($act, "& '([^']+)' env --cleanup").Groups[1].Value
if (-not $self) { 'could not find the vfox path in the hook'; return }
$act = $act.Replace($self, $Stub)
function Runs([string]$what) { $env:HOOK_RUNS = 0; $null = prompt *>&1; "{0,-52} vfox env runs for one prompt: {1}" -f $what, $env:HOOK_RUNS }
$env:HOOK_RUNS = 0
function prompt { 'first> ' }
Invoke-Expression $act
Runs 'after the first activation'
if ($Style -eq 'chained') {
    Copy-Item function:prompt function:OldPrompt
    function prompt { '(venv) ' + (OldPrompt) }
} else {
    function prompt { 'second> ' }
}
Invoke-Expression $act
Runs "after the reload ($Style prompt)"
Invoke-Expression $act
Runs 'after a third activation'
