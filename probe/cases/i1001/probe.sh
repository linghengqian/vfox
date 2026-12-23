#!/usr/bin/env bash
# probe for version-fox/vfox#1001: a relative or ~ storage.sdkPath is resolved against the current directory
# Note for runners: `vfox use -g` writes the user's PATH to the registry on Windows; run it on a throwaway machine.
. "${PROBE_LIB:?run this through probe/run-probes.sh}"
newcase sdkpath

# showsh 'CMD': like show, but for a command line that needs the shell (quotes, || and &&, cd).
showsh() {
  echo "\$ $1"
  eval "$1"
  local rc=$?
  echo "[exit $rc]"
  return 0
}

tool=alphatool
if [ "$PROBE_OS" = windows ]; then tool=alphatool.cmd; fi

section "Test plugin (alpha.lua of the issue)"
if [ "$PROBE_OS" = windows ]; then
  # os.execute runs cmd.exe on Windows, where the issue's `mkdir -p '...'` cannot work: same plugin, portable PostInstall.
  fakeplugin alpha 1.0.0 2.0.0
  cp "$CASE/alpha.lua" ./alpha.lua
else
  cat >alpha.lua <<'LUA'
PLUGIN = {name="alpha", version="0.0.1", description="demo", author="demo", minRuntimeVersion="0.0.0"}
function PLUGIN:Available(ctx) return {{version="1.0.0"}, {version="2.0.0"}} end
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
show vfox add --source ./alpha.lua

section "To reproduce, part 1: a relative storage.sdkPath"
activate
mkdir dirA dirB
show vfox config storage.sdkPath sdks
echo "\$ (the storage key of ~/.vfox/config.yaml)"
awk '/^storage:/{n=2} n>0{print; n--}' "$HOME/.vfox/config.yaml"
showsh 'cd dirA'
show vfox install -y alpha@1.0.0
show vfox use -g alpha@1.0.0
prompt
showsh "command -v $tool"
if [ "$PROBE_OS" = windows ]; then show cmd //c "$tool"; else show "$tool"; fi

section "after cd to dirB (and the next prompt)"
showsh 'cd ../dirB'
prompt
showsh "command -v $tool || echo \"not found\""
show vfox current alpha
show vfox doctor
showsh 'LC_ALL=C ls -A . ../dirA'
if [ "$PROBE_OS" != windows ]; then
  echo "\$ readlink ~/.vfox/sdks/alpha   (prefix before dirA cut)"
  readlink "$HOME/.vfox/sdks/alpha" | sed 's|^.*/dirA/|.../dirA/|'
fi
show vfox list alpha

section "back in dirA, after the next prompt"
showsh 'cd ../dirA'
prompt
showsh "command -v $tool"

section "To reproduce, part 2: a ~ that the shell did not expand"
showsh 'cd ../dirB'
showsh "vfox config storage.sdkPath '~/vfox-sdks'"
echo "\$ (the storage key of ~/.vfox/config.yaml)"
awk '/^storage:/{n=2} n>0{print; n--}' "$HOME/.vfox/config.yaml"
showsh 'cd ../dirA && vfox install -y alpha@2.0.0'
showsh 'LC_ALL=C ls -A'

section "The same ~ written by hand in config.yaml, command run in a new directory"
mkdir "$CASE/proj/dirC"
showsh 'cd "$CASE/proj/dirC"'
printf 'storage:\n    sdkPath: ~/vfox-sdks\n' >"$HOME/.vfox/config.yaml"
show vfox config storage.sdkPath
showsh 'LC_ALL=C ls -A'
