#!/usr/bin/env bash
# probe for version-fox/vfox#1015: logger output goes to stdout (--debug lines and two warnings corrupt --json, env and activate output)
. "${PROBE_LIB:?run this through probe/run-probes.sh}"
# One pipe for stdout and stderr, so that the transcript shows them in the order vfox wrote them.
exec 2>&1
newcase logger

# NO_COLOR keeps pterm from adding colour codes, so the byte counts of head -c are the same on every OS.
NO_COLOR=1
export NO_COLOR

# pipe 'PIPELINE': print the pipeline as typed and run it with bash. A pipeline ends in head, so its exit
# status says nothing and none is printed; the empty line ends output that does not end in a newline.
pipe() {
  echo "\$ $1"
  bash -c "$1"
  echo
}

# same ARGS...: run vfox twice without and once with --debug (stderr discarded) and say whether the stdout of the
# --debug run is the same. The output goes to files, not to $(...): activate puts the parent's process id into its
# session directory, so a command substitution would differ between runs for that reason alone.
same() {
  vfox "$@" >"$CASE/same.a" 2>/dev/null
  vfox "$@" >"$CASE/same.b" 2>/dev/null
  vfox --debug "$@" >"$CASE/same.c" 2>/dev/null
  if ! cmp -s "$CASE/same.a" "$CASE/same.b"; then
    echo "not comparable (differs between two runs without --debug): vfox $*"
  elif cmp -s "$CASE/same.a" "$CASE/same.c"; then
    echo "same stdout with --debug:      vfox $*"
  else
    echo "DIFFERENT stdout with --debug: vfox $*"
  fi
}

section "setup: the issue's test plugin alpha, versions 1.0.0 1.1.0 2.0.0"
if [ "$PROBE_OS" = windows ]; then
  # the issue's plugin calls mkdir -p and chmod, which cmd.exe does not have; fakeplugin does the same with cmd.exe
  fakeplugin alpha 1.0.0 1.1.0 2.0.0
else
  cat >"$CASE/alpha.lua" <<'LUA'
PLUGIN = {name="alpha", version="0.0.1", description="demo", author="demo", minRuntimeVersion="0.0.0"}
function PLUGIN:Available(ctx) return {{version="1.0.0"}, {version="1.1.0"}, {version="2.0.0"}} end
function PLUGIN:PreInstall(ctx) return {version=ctx.version} end
function PLUGIN:PostInstall(ctx)
  local bin = ctx.sdkInfo["alpha"].path .. "/bin"
  os.execute("mkdir -p '" .. bin .. "'")
  local f = assert(io.open(bin .. "/alphatool", "w"))
  f:write("#!/bin/sh\necho alphatool " .. ctx.sdkInfo["alpha"].version .. "\n")
  f:close()
  os.execute("chmod +x '" .. bin .. "/alphatool'")
end
function PLUGIN:EnvKeys(ctx) return {{key="PATH", value=ctx.path .. "/bin"}} end
LUA
fi
cd "$CASE" || exit 1
show vfox add --source ./alpha.lua
show vfox install -y alpha@1.0.0 alpha@1.1.0 alpha@2.0.0
cd "$CASE/proj" || exit 1
show vfox list alpha

section "1. --debug lines are on stdout (stderr discarded), so --json and env output no longer parse"
printf '[tools]\nalpha = "1.1.0"\n' >.vfox.toml
pipe 'vfox --debug current --json 2>/dev/null | head -6'
pipe 'vfox --debug env -s bash 2>/dev/null | head -6'

section "1b. first line of the other commands with --debug (stderr discarded)"
pipe 'vfox --debug doctor --json 2>/dev/null | head -1'
pipe 'vfox --debug env --json 2>/dev/null | head -1'
pipe 'vfox --debug activate bash 2>/dev/null | head -1'
pipe 'vfox --debug info --json alpha@1.1.0 2>/dev/null | head -1'

section "1c. the debug lines are not on stderr"
pipe 'vfox --debug current --json 2>&1 >/dev/null'

section "1d. without --debug stdout is only the document or the shell code"
pipe 'vfox current --json | head -3'
pipe 'vfox env -s bash | head -c 120'

section "1e. stdout with and without --debug"
same current --json
same doctor --json
same info --json alpha@1.1.0
same env --json
same env -s bash
same activate bash

section "1f. eval of the shell code of --debug activate, in a directory without a .vfox.toml (bash words differ by version, so the prefix is cut)"
mkdir -p "$CASE/empty"
(cd "$CASE/empty" && pipe 'eval "$(vfox --debug activate bash)" 2>&1 | sed -e "s/^bash: //" -e "s/^eval: //" -e "s/^line [0-9]*: //" | head -4')

section "1g. the same eval in the project directory of the steps above (it has a .vfox.toml naming alpha)"
pipe 'eval "$(vfox --debug activate bash)" 2>&1 | sed -e "s/^bash: //" -e "s/^eval: //" -e "s/^line [0-9]*: //" | head -5'

section "2. a stray *.lua file in the plugin directory: 'Found old plugin format' with no newline, no --debug"
echo "-- stray" >~/.vfox/plugin/oldstyle.lua
pipe 'vfox list 2>/dev/null | head -c 100'
pipe 'vfox doctor --json 2>/dev/null | head -c 120'
pipe 'vfox current --json 2>/dev/null | head -c 120'
# update --all asks the registry; point it at a closed local port so that the probe never uses the network
vfox config registry.address http://127.0.0.1:1 >/dev/null 2>&1
pipe 'vfox update --all 2>/dev/null | head -1'
rm ~/.vfox/plugin/oldstyle.lua

section "3. a .vfox.toml that does not parse: the real error is glued to an unrelated message (stdout and stderr together)"
printf '[tools\nalpha = ' >.vfox.toml
show vfox uninstall alpha@
show vfox install -y alpha
show vfox use alpha@

section "3b. the same uninstall, stdout only and stderr only"
pipe 'vfox uninstall alpha@ 2>/dev/null'
pipe 'vfox uninstall alpha@ 2>&1 >/dev/null'
