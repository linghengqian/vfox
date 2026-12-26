# what the prompt that the hook wraps sees: $? and $LASTEXITCODE after a failing native command, a failing cmdlet and a success
param($Root, $ProfileFile)
$global:seen = ''
function prompt { $global:seen = "ok=$($?) exit=$($global:LASTEXITCODE)"; 'theme> ' }
. $ProfileFile
Set-Location (Join-Path $Root project)
$isWin = ($PSVersionTable.PSEdition -eq 'Desktop') -or ($IsWindows -eq $true)
if ($isWin) { cmd.exe /c exit 3 } else { sh -c 'exit 3' }
$null = prompt
"after a failing native command:  the prompt saw $seen"
Get-Item (Join-Path $Root 'no-such-file') -ErrorAction SilentlyContinue
$null = prompt
"after a failing cmdlet:          the prompt saw $seen"
if ($isWin) { cmd.exe /c exit 0 } else { sh -c 'exit 0' }
$null = prompt
"after a command that succeeded:  the prompt saw $seen"
$global:LASTEXITCODE = 7
Get-Item $Root | Out-Null
$null = prompt
"after a cmdlet that succeeded:   the prompt saw $seen"
