param($HomeDir)
# PowerShell scenarios: the order of the entries in PATH after the hook ran. The binary under test is vfox.exe in $HomeDir\bin.
$ErrorActionPreference = 'Continue'
$base = $env:PATH
function Order {
    $names = foreach ($e in ($env:PATH -split ';')) {
        $n = $e.ToLower().Replace('\', '/').TrimEnd('/')
        if ($n -match '/\.vfox/.*sdks/demo(/bin)?$') { '<vfox SDK>' }
        elseif ($n -match '/kept$') { 'kept' }
        elseif ($n -match '/venv/(scripts|bin)$') { 'venv' }
        elseif ($n -match '/conda(/scripts|/library/bin)?$') { 'conda' }
        elseif ($n -match '/other$') { 'other' }
    }
    $names -join ' '
}
function Fresh {
    Remove-Item Env:VIRTUAL_ENV, Env:CONDA_PREFIX, Env:__VFOX_PID, Env:__VFOX_SHELL, Env:__VFOX_ORIG_PATH, Env:__VFOX_INITIALIZED, Env:__VFOX_CURTMPPATH -ErrorAction SilentlyContinue
    $env:PATH = $base
}
$vf = Join-Path $HomeDir 'bin\vfox.exe'
# a global SDK, set in a PowerShell session that has the hook
Fresh
Invoke-Expression "$(& $vf activate pwsh | Out-String)"
& $vf use -g demo@1.0.0 | Select-Object -Last 1
$null = New-Item -ItemType Directory -Force -Path "$HomeDir\.vfox", "$HomeDir\venv\Scripts"

function Case($title, [scriptblock]$setup) {
    Fresh
    & $setup
    Invoke-Expression "$(& $vf activate pwsh | Out-String)"
    $null = prompt; $null = prompt
    '{0,-46} {1}' -f $title, (Order)
}
Set-Content -Path "$HomeDir\.vfox\config.yaml" -Value @('path:', '  preserve: ["~/kept"]')
Case 'P1 path.preserve before activate:' { $env:PATH = "$HomeDir\kept;$base" }
Case 'P2 venv active before activate:' { $env:VIRTUAL_ENV = "$HomeDir\venv"; $env:PATH = "$HomeDir\venv\Scripts;$base" }
Case 'P3 venv, VIRTUAL_ENV spelled in capitals:' { $env:VIRTUAL_ENV = "$HomeDir\venv".ToUpper(); $env:PATH = "$HomeDir\venv\Scripts;$base" }
Case 'P4 conda env active before activate:' { $env:CONDA_PREFIX = "$HomeDir\conda"; $env:PATH = "$HomeDir\conda\Library\bin;$HomeDir\conda\Scripts;$HomeDir\conda;$base" }
Case 'P5 nothing preserved, other in front:' { $env:PATH = "$HomeDir\other;$base" }
Case 'P6 PATH with an empty entry and kept:' { $env:PATH = "$HomeDir\kept;;$base" }
Case 'P7 kept with a trailing backslash:' { $env:PATH = "$HomeDir\kept\;$base" }
