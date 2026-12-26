# two chained reloads: hook1, a venv style prompt over it, the profile read again (hook2), an editor style prompt over that, the profile read again (hook3)
param($Root, $ProfileFile)
. $ProfileFile
Set-Location (Join-Path $Root project)
function Draw { try { $o = & { prompt } *>&1 | Out-String } catch { $o = 'ERROR: ' + $_.Exception.Message }; $t = $o.Trim(); '{0} [{1}] ({2} lines)' -f $args[0], $t.Substring(0, [Math]::Min(100, $t.Length)).Replace("`n", ' '), @($o -split "`n").Count }
Draw 'start:                       '
Copy-Item function:prompt function:_OLD_VIRTUAL_PROMPT
$env:VENV_MODIFIER = '(venv) '
function global:prompt { Write-Host -NoNewline $env:VENV_MODIFIER; _OLD_VIRTUAL_PROMPT }
. $ProfileFile
Draw 'venv prompt, profile read again:'
$Global:__EditorOriginalPrompt = $function:prompt
function Global:prompt { $p = & $Global:__EditorOriginalPrompt; '[editor] ' + $p }
. $ProfileFile
Draw 'editor prompt, profile read again:'
Set-Location $Root
$null = prompt *>&1
"back at the root: DEMO_VERSION=$env:DEMO_VERSION"
Set-Location (Join-Path $Root project)
$null = prompt *>&1
"in the project:   DEMO_VERSION=$env:DEMO_VERSION"
