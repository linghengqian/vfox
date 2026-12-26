# Windows part of the vfox-cmake check. Runs in Windows PowerShell 5.1 / pwsh on a throwaway runner.
$ErrorActionPreference = 'Continue'
$work = Join-Path $env:RUNNER_TEMP 'cmake-check'
New-Item -ItemType Directory -Force $work | Out-Null
function NewHome($name) {
    $h = Join-Path $work $name
    New-Item -ItemType Directory -Force $h | Out-Null
    $env:USERPROFILE = $h
    $env:HOME = $h
    $env:VFOX_HOME = ''
    Remove-Item Env:VFOX_HOME -ErrorAction SilentlyContinue
    vfox add --source "$work\p.zip" cmake 2>&1 | Select-Object -Last 1
}
git -C "$env:VERIFY_REPOS/vfox-cmake" archive --format=zip -o "$work\p.zip" HEAD
$origPath = $env:PATH
"--- runner: $([System.Environment]::OSVersion.VersionString), PowerShell $($PSVersionTable.PSVersion)"
"--- vfox: $(vfox --version)"

"=== W1. install, use -g, env, exec (real download from cmake.org)"
NewHome 'home-install'
Invoke-Expression ((& vfox activate pwsh) | Out-String)
vfox search cmake 2>&1 | Select-Object -First 5
vfox install --yes cmake@3.31.6 2>&1 | Select-Object -Last 4
Get-ChildItem "$env:USERPROFILE\.vfox\cache\cmake" | ForEach-Object { $_.FullName }
Get-ChildItem (Get-ChildItem "$env:USERPROFILE\.vfox\cache\cmake")[0].FullName | ForEach-Object { $_.Name }
vfox use --global cmake@3.31.6 2>&1 | Select-Object -Last 2
Invoke-Expression ((& vfox env -s pwsh) | Out-String)
"PATH entries that mention cmake:"
($env:PATH -split ';') | Where-Object { $_ -match 'cmake' }
"Get-Command: $((Get-Command cmake -ErrorAction SilentlyContinue).Source)"
cmake --version | Select-Object -First 1
"-- user PATH in the registry (entries that mention cmake):"
([Environment]::GetEnvironmentVariable('Path','User') -split ';') | Where-Object { $_ -match 'cmake' }
"-- cmd.exe resolves it with PATH from the registry?"
$u = [Environment]::GetEnvironmentVariable('Path','User'); $m = [Environment]::GetEnvironmentVariable('Path','Machine')
cmd.exe /d /c "set PATH=$u;$m&& where cmake & cmake --version" 2>&1 | Select-Object -First 4
"-- vfox exec with and without extension"
vfox exec cmake@3.31.6 -- cmake --version 2>&1 | Select-Object -First 2
vfox exec cmake@3.31.6 -- cmake.exe --version 2>&1 | Select-Object -First 2

"=== W2. link --detect on the runner's own PATH"
NewHome 'home-detect-default'
$env:PATH = $origPath
"cmake on PATH: $((Get-Command cmake -All -ErrorAction SilentlyContinue | ForEach-Object { $_.Source }) -join ' | ')"
"chocolatey shim present: $(Test-Path 'C:\ProgramData\chocolatey\bin\cmake.exe')"
vfox link --detect cmake --yes 2>&1 | Select-Object -First 8

"=== W3. link --detect: the same cmake.exe copied to directories with a space, with parentheses, and plain"
$src = Join-Path $env:ProgramFiles 'CMake\bin'
$sys = "$env:SystemRoot\System32;$env:SystemRoot"
foreach ($name in @('plain', 'with space', 'paren (x86)')) {
    $bin = Join-Path $work "$name\CMake\bin"
    New-Item -ItemType Directory -Force $bin | Out-Null
    Copy-Item "$src\cmake.exe" $bin
    & "$bin\cmake.exe" --version | Select-Object -First 1
    NewHome ('home-detect-' + ($name -replace '[^a-z]', ''))
    $env:PATH = "$bin;$sys"
    "--- PATH starts with: $bin"
    vfox link --detect cmake --yes 2>&1 | Select-Object -First 5
}
$env:PATH = $origPath

"=== W4. the Program Files (x86) location the plugin names in docs/detect.md"
$x86 = ${env:ProgramFiles(x86)}
"ProgramFiles(x86) = $x86"
$bin = Join-Path $x86 'CMake\bin'
New-Item -ItemType Directory -Force $bin | Out-Null
Copy-Item "$src\cmake.exe" $bin
NewHome 'home-detect-x86'
$env:PATH = $sys
vfox link --detect cmake --yes 2>&1 | Select-Object -First 5
Remove-Item -Recurse -Force (Join-Path $x86 'CMake')
$env:PATH = $origPath
