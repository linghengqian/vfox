#!/usr/bin/env bash
# probe for version-fox/vfox#1030: PowerShell: a pwsh started from an activated pwsh gets no prompt hook
# needs: pwsh
. "${PROBE_LIB:?run this through probe/run-probes.sh}"
newcase demo
# The flag under test must not come from the machine that runs the probe.
unset __VFOX_INITIALIZED
export POWERSHELL_UPDATECHECK=Off POWERSHELL_TELEMETRY_OPTOUT=1
cd "$CASE" || exit 1

# The demo plugin of the issue (alpha.lua): the portable helper writes the same hooks and layout
# (bin/alphatool, with the version 1.0.0 and 1.1.0) and a .cmd file on Windows.
fakeplugin alpha 1.0.0 1.1.0

# A project directory whose .vfox.toml selects alpha 1.1.0.
mkdir -p "$HOME/projA"
printf '[tools]\nalpha = "1.1.0"\n' >"$HOME/projA/.vfox.toml"
PROJ=$HOME/projA
if [ "$PROBE_OS" = windows ]; then PROJ=$(cygpath -w "$PROJ"); fi

# outer.ps1 as in the issue. Only what is printed differs: the path of alphatool is shortened (from ".vfox/" on, no ".cmd")
# so that the transcript reads the same on every OS, and a flag that holds the shell's own PID is printed as <own pid>
# so that it also reads the same on a build that stores the PID. The helpers are defined again inside the nested block.
cat >outer.ps1 <<'EOF'
param([string]$Proj, [string]$DropFlag)
function Show-Flag { if ($env:__VFOX_INITIALIZED -eq [string]$PID) { '<own pid>' } else { $env:__VFOX_INITIALIZED } }
function Show-Tool { $s = (Get-Command alphatool -ErrorAction SilentlyContinue).Source; if ($s) { $s -replace '^.*[\\/](\.vfox[\\/])', '$1' -replace '\\', '/' -replace '\.cmd$', '' } }
vfox activate pwsh | Out-String | Invoke-Expression      # the line in $PROFILE
"outer:  __VFOX_INITIALIZED=$(Show-Flag), vfox prompt installed: $((Get-Command prompt).Definition -match 'env -s pwsh')"
Set-Location $Proj; $null = prompt                       # what PowerShell does before it shows the next prompt
"outer:  after cd to the project, alphatool = $(Show-Tool)"
Set-Location ~
if ($DropFlag -eq 'yes') { Remove-Item env:__VFOX_INITIALIZED }
pwsh -NoProfile -Command {
    param($Proj)
    function Show-Flag { if ($env:__VFOX_INITIALIZED -eq [string]$PID) { '<own pid>' } else { $env:__VFOX_INITIALIZED } }
    function Show-Tool { $s = (Get-Command alphatool -ErrorAction SilentlyContinue).Source; if ($s) { $s -replace '^.*[\\/](\.vfox[\\/])', '$1' -replace '\\', '/' -replace '\.cmd$', '' } }
    vfox activate pwsh | Out-String | Invoke-Expression  # the line in $PROFILE of the nested shell
    "nested: __VFOX_INITIALIZED=$(Show-Flag), vfox prompt installed: $((Get-Command prompt).Definition -match 'env -s pwsh')"
    Set-Location $Proj; $null = prompt
    "nested: after cd to the project, alphatool = $(Show-Tool)"
} -args $Proj
EOF

section "setup: vfox add --source ./alpha.lua && vfox install -y alpha@1.1.0"
show vfox add --source ./alpha.lua
show vfox install -y alpha@1.1.0

section "pwsh -NoProfile -File outer.ps1 ~/projA no          (a pwsh started from an activated pwsh)"
show pwsh -NoProfile -File outer.ps1 "$PROJ" no

section "pwsh -NoProfile -File outer.ps1 ~/projA yes         (the flag is removed before the nested shell starts)"
show pwsh -NoProfile -File outer.ps1 "$PROJ" yes
