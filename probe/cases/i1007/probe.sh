#!/usr/bin/env bash
# probe for version-fox/vfox#1007: variables an SDK exports (ALPHA_HOME here) stay set after cd out of the project, unuse or "system"
. "${PROBE_LIB:?run this through probe/run-probes.sh}"

newcase demo
ORIG_PATH=$PATH
tool=alphatool
[ "$PROBE_OS" = windows ] && tool=alphatool.cmd

# norm VALUE: a path with the scratch HOME shown as ~, / as the separator and the session directory unnamed
norm() {
  printf '%s\n' "$1" | sed -e 's|\\|/|g' -e 's|^.*/demo/home|~|' -e 's|^~/\.vfox/tmp/[^/]*|~/.vfox/tmp/<session>|'
}

# state: the two things the issue looks at
state() {
  local home_v tool_v
  if [ -n "${ALPHA_HOME:-}" ]; then home_v=$(norm "$ALPHA_HOME"); else home_v='<unset>'; fi
  if tool_v=$(command -v "$tool" 2>/dev/null); then tool_v=$(norm "$tool_v"); else tool_v=no; fi
  echo "    ALPHA_HOME=$home_v   alphatool on PATH: $tool_v"
}

# run LINE: print LINE as a user types it (~ stays ~), run it in this shell, print the exit status
run() {
  printf '$ %s\n' "$1"
  eval "$1"
  echo "[exit $?]"
}

# exists_check: is the directory ALPHA_HOME names still there?
exists_check() {
  if [ -e "${ALPHA_HOME:-/nonexistent}" ]; then
    echo '    does $ALPHA_HOME still exist on disk? yes'
  else
    echo '    does $ALPHA_HOME still exist on disk? no'
  fi
}

# fresh CODE [ARG...]: CODE in a new shell process that has not seen this session (what a second terminal is);
# state, norm, prompt and activate are defined there, ARG... are its $1, $2, ...
fresh() {
  local code=$1
  shift
  bash -c "$(declare -f norm state prompt activate); tool=$tool; "'
    unset ALPHA_HOME __VFOX_PID __VFOX_SHELL __VFOX_CURTMPPATH __VFOX_ORIG_PATH __VFOX_INITIALIZED __VFOX_EXEC_VERSIONS
    PATH=$1
    shift
    '"$code" _ "$ORIG_PATH" "$@"
}

section "vfox"
show vfox --version

section "setup: the test plugin of the issue (alpha), one version installed"
cd "$HOME" || exit 1
if [ "$PROBE_OS" = windows ]; then
  # os.execute("mkdir -p ...") and chmod do not work in cmd.exe: the same plugin, with the directory and the tool
  # script written the way the portable fakeplugin of probe-lib does it
  fakeplugin alpha 1.0.0 1.1.0
  cat >>"$CASE/alpha.lua" <<'LUA'
function PLUGIN:EnvKeys(ctx)
  return {{key="PATH", value=ctx.path .. "/bin"}, {key="ALPHA_HOME", value=ctx.path}}
end
LUA
  cp "$CASE/alpha.lua" ./alpha.lua
else
  cat >alpha.lua <<'LUA'
PLUGIN = {name="alpha", version="0.0.1", description="demo", author="demo", minRuntimeVersion="0.0.0"}
function PLUGIN:Available(ctx) return {{version="1.0.0"}, {version="1.1.0"}} end
function PLUGIN:PreInstall(ctx) return {version=ctx.version} end
function PLUGIN:PostInstall(ctx)
  local bin = ctx.sdkInfo["alpha"].path .. "/bin"
  os.execute("mkdir -p '" .. bin .. "'")
  local f = assert(io.open(bin .. "/alphatool", "w"))
  f:write("#!/bin/sh\necho alphatool " .. ctx.sdkInfo["alpha"].version .. "\n")
  f:close()
  os.execute("chmod +x '" .. bin .. "/alphatool'")
end
function PLUGIN:EnvKeys(ctx)
  return {{key="PATH", value=ctx.path .. "/bin"}, {key="ALPHA_HOME", value=ctx.path}}
end
LUA
fi
show vfox add --source ./alpha.lua
show vfox install -y alpha@1.1.0
mkdir -p "$HOME/projA" "$HOME/plain" "$HOME/projS"
printf '[tools]\nalpha = "system"\n' >"$HOME/projS/.vfox.toml"

section "1. leave a project (no tool configured in the directory we cd to)"
echo '$ eval "$(vfox activate bash)"'
activate
run 'cd ~/projA && vfox use -p alpha@1.1.0'
prompt
echo "in projA (after the next prompt):"
state
run 'cd ~/plain'
prompt
echo "after 'cd ~/plain' (one prompt):"
state
prompt
echo "after 'cd ~/plain' (two prompts):"
state
run 'echo "$ALPHA_HOME"'
echo "a new shell started in the same directory:"
fresh 'eval "$(vfox activate bash)"; state'

section "2. vfox unuse -p in the same shell"
run 'cd ~/projA'
prompt
prompt
echo "back in projA:"
state
run 'vfox unuse -p alpha'
prompt
echo "after 'vfox unuse -p alpha' (one prompt):"
state
prompt
echo "after 'vfox unuse -p alpha' (two prompts):"
state
exists_check

section "3. it is not the env-state cache: delete it before every prompt"
echo '$ eval "$(vfox activate bash)"'
activate
run 'cd ~/projA'
printf '[tools]\nalpha = "1.1.0"\n' >.vfox.toml
rm -f "$__VFOX_CURTMPPATH/env-state.json"
prompt
echo "in projA, cache removed before the prompt:"
state
run 'cd ~/plain'
rm -f "$__VFOX_CURTMPPATH/env-state.json"
prompt
rm -f "$__VFOX_CURTMPPATH/env-state.json"
prompt
echo "plain dir, cache removed before each prompt:"
state

section "4. the last two lines of 'To reproduce', typed as in the issue, after leaving the project once"
run 'cd ~/projA && vfox use -p alpha@1.1.0'
prompt
run 'cd ~/plain'
prompt
echo "stale before the next line:"
state
run 'cd ~/projA && vfox unuse -p alpha'
prompt
echo "after the next prompt:"
state
exists_check

section "5. other ways to stop using the SDK: unuse -s, unuse -g, use alpha@system"
run 'cd ~/plain'
run 'vfox use -s alpha@1.1.0'
prompt
echo "session scope, in plain dir:"
state
run 'vfox unuse -s alpha'
prompt
prompt
echo "after 'vfox unuse -s alpha':"
state
if [ "$PROBE_OS" = windows ]; then
  echo "(global scope skipped here: on Windows 'use -g' writes the user environment in the registry)"
else
  run 'vfox use -g alpha@1.1.0'
  prompt
  echo "global scope, in plain dir:"
  state
  run 'vfox unuse -g alpha'
  prompt
  prompt
  echo "after 'vfox unuse -g alpha':"
  state
fi
run 'cd ~/projA && vfox use -p alpha@1.1.0'
prompt
echo "in projA:"
state
run 'vfox use -p alpha@system'
prompt
prompt
echo "after 'vfox use -p alpha@system' (the directory is projA):"
state
echo "a new shell started in the same directory:"
fresh 'eval "$(vfox activate bash)"; state'

section "6. the documented 'system' version: a closer scope says system, a lower scope selects alpha"
# a new shell, so that nothing is left over from above; the lower scope is the global one except on Windows
if [ "$PROBE_OS" = windows ]; then
  lower=-s
  lowername=session
else
  lower=-g
  lowername=global
fi
fresh '
  activate
  cd "$HOME/plain"
  vfox use "$1" alpha@1.1.0 >/dev/null 2>&1
  prompt
  prompt
  echo "$2 alpha@1.1.0, plain dir:"
  state
  cd "$HOME/projS"
  prompt
  prompt
  echo "cd to projS (.vfox.toml: alpha = \"system\"):"
  state
' "$lower" "$lowername"
echo "a new shell started in projS:"
(cd "$HOME/projS" && fresh 'eval "$(vfox activate bash)"; state')
