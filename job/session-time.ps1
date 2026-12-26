# the cost of one prompt with the real vfox: the profile has no prompt of its own, a venv style prompt wraps the hook, the profile is read again
param($Root, $ProfileFile)
. $ProfileFile
Set-Location (Join-Path $Root project)
function Avg { $t = Measure-Command { 1..30 | ForEach-Object { $null = prompt *>&1 } }; [math]::Round($t.TotalMilliseconds / 30, 1) }
$null = Avg
"one hook:                              {0} ms per prompt" -f (Avg)
Copy-Item function:prompt function:_OLD_VIRTUAL_PROMPT
function global:prompt { Write-Host -NoNewline '(venv) '; _OLD_VIRTUAL_PROMPT }
"venv style prompt over it, no reload:  {0} ms per prompt" -f (Avg)
. $ProfileFile
"after the profile was read again:      {0} ms per prompt" -f (Avg)
