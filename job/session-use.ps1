# the profile (own prompt first) is read twice, then `vfox use -s` in the session
param($Root, $ProfileFile, $Who)
. $ProfileFile
. $ProfileFile
Set-Location $Root
$null = prompt
"at the root before use -s: DEMO_VERSION=$env:DEMO_VERSION"
& "vfox-$Who" use -s demo@2.0.0 2>&1 | ForEach-Object { "$_" } | Select-Object -Last 1
$null = prompt
"at the root after use -s:  DEMO_VERSION=$env:DEMO_VERSION"
Set-Location (Join-Path $Root project)
$null = prompt
"in the project:            DEMO_VERSION=$env:DEMO_VERSION"
