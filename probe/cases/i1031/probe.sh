#!/usr/bin/env bash
# probe for version-fox/vfox#1031: PowerShell prompt hook hides the status of the last command from the prompt it wraps
# needs: pwsh
. "${PROBE_LIB:?run this through probe/run-probes.sh}"
newcase status

# No banners, no update notices in the transcript.
export POWERSHELL_TELEMETRY_OPTOUT=1 POWERSHELL_UPDATECHECK=Off DOTNET_CLI_TELEMETRY_OPTOUT=1
# A shell that inherits this variable skips the hook (a separate issue); start clean.
unset __VFOX_INITIALIZED

# A failing native command: `sh -c 'exit 3'` as in the issue. On Windows `sh` may not be on the PATH that
# pwsh gets, so there it is `cmd /c 'exit 3'` (the only change to the scripts of the issue).
failing_native() {
  if [ "$PROBE_OS" = windows ]; then
    sed "s|sh -c 'exit 3'|cmd /c 'exit 3'|" "$1" >"$1.tmp" && mv "$1.tmp" "$1"
  fi
}

section "versions"
show vfox --version
show pwsh --version

# status.ps1 exactly as in "To reproduce" of the issue.
cat >status.ps1 <<'EOF'
function prompt {      # stands for a theme: it reads the status of the last command first
    $q = $global:?
    $code = $global:LASTEXITCODE
    "THEME-PROMPT sees: dollar-question=$q LASTEXITCODE=$code"
}
"--- without vfox: a command exits 3, then the next prompt is drawn"
& sh -c 'exit 3'
prompt
"--- the theme is installed first, then vfox is activated (what appending the activation line to `$PROFILE gives)"
vfox activate pwsh | Out-String | Invoke-Expression
& sh -c 'exit 3'
prompt
EOF
failing_native status.ps1

section "status.ps1 of the issue"
show cat status.ps1

section "run it: pwsh -NoProfile -File status.ps1"
show pwsh -NoProfile -File status.ps1

# The same script with the activation line that the quick start appends to $PROFILE.
sed 's#^vfox activate pwsh | Out-String | Invoke-Expression$#Invoke-Expression "$(vfox activate pwsh)"#' status.ps1 >status-quoted.ps1

section "the same with the activation line of the quick start: Invoke-Expression \"\$(vfox activate pwsh)\""
show grep -n 'activate' status-quoted.ps1
show pwsh -NoProfile -File status-quoted.ps1

# What `vfox env -s pwsh` does to the status by itself.
cat >cause.ps1 <<'EOF'
& sh -c 'exit 3'
"before vfox env: dollar-question=$? LASTEXITCODE=$LASTEXITCODE"
$export = & vfox env -s pwsh
"after vfox env:  dollar-question=$? LASTEXITCODE=$LASTEXITCODE"
EOF
failing_native cause.ps1

section "cause: the native command vfox env -s pwsh overwrites both"
show pwsh -NoProfile -File cause.ps1

# The bash hook runs the same `vfox env` before the prompt function of the user, and keeps the status.
# PROMPT_COMMAND="_vfox_hook;theme" runs the two in this order; a script has no prompt, so call them.
section "for comparison: the bash hook (internal/shell/bash.go: previous_exit_status)"
activate
theme() { echo "THEME-PROMPT sees: status=$?"; }
echo "\$ sh -c 'exit 3'; _vfox_hook; theme"
sh -c 'exit 3'
_vfox_hook
theme
