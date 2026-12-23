#!/usr/bin/env bash
# probe for version-fox/vfox#1053: vfox link --detect offers directories that vfox itself owns
# platforms: linux macos
. "${PROBE_LIB:?run this through probe/run-probes.sh}"

# The demo plugin of the issue, written out as the issue shows it, to ./alpha.lua of the project directory.
write_alpha() {
  cat >alpha.lua <<'LUA'
PLUGIN = {name="alpha", version="0.0.1", description="demo", author="demo", minRuntimeVersion="0.0.0"}
function PLUGIN:Available(ctx) return {{version="1.0.0"}, {version="1.1.0"}} end
function PLUGIN:PreInstall(ctx) return {version=ctx.version} end
function PLUGIN:PostInstall(ctx)
  local info = ctx.sdkInfo["alpha"]
  local bin = info.path .. "/bin"
  os.execute("mkdir -p '" .. bin .. "'")
  local f = assert(io.open(bin .. "/alphatool", "w"))
  f:write("#!/bin/sh\necho alphatool " .. info.version .. "\n")
  f:close()
  os.execute("chmod +x '" .. bin .. "/alphatool'")
end
function PLUGIN:EnvKeys(ctx) return {{key="PATH", value=ctx.path .. "/bin"}} end
-- a typical detector: it found the directory of an `alphatool` that is on PATH (here given by ALPHA_FOUND)
function PLUGIN:Detect(ctx)
  local path = os.getenv("ALPHA_FOUND")
  if path == nil or path == "" then return {} end
  return {{version = "found-on-path", path = path, note = "the directory of an alphatool on PATH"}}
end
LUA
}

# tidy: the temporary directory and the home directory of the case read /home/user in the transcript
tidy() { sed -e "s#$HOME#/home/user#g" -e "s#$PROBE_TMP#/tmp/probe#g"; }
# runt CMD...: run it, print its output (tidied) and its exit status
runt() {
  "$@" 2>&1 | tidy
  echo "[exit ${PIPESTATUS[0]}]"
}
# showt CMD...: like show, with the output tidied
showt() {
  echo "\$ $*"
  runt "$@"
}

##############################################################################
newcase case1
write_alpha
activate
section "case 1: the directory behind the global link that vfox use -g made"
showt vfox add --source ./alpha.lua
showt vfox install -y alpha@1.0.0
showt vfox use -g alpha@1.0.0
echo "\$ ls -l ~/.vfox/sdks   (only the name and the target are kept)"
ls -l "$HOME/.vfox/sdks" | sed -n 's/^.* \([^ ]* -> .*\)$/\1/p' | tidy
echo "\$ ALPHA_FOUND=~/.vfox/sdks/alpha vfox link --detect --yes alpha"
ALPHA_FOUND=$HOME/.vfox/sdks/alpha runt vfox link --detect --yes alpha
showt vfox exec alpha@found-on-path -- alphatool
section "case 1: after vfox install alpha@1.1.0 and vfox use -g alpha@1.1.0"
showt vfox install -y alpha@1.1.0
showt vfox use -g alpha@1.1.0
showt vfox exec alpha@found-on-path -- alphatool
showt vfox list alpha

##############################################################################
newcase case2
write_alpha
export VFOX_HOME=$HOME/vox-home
activate
section "case 2: a VFOX_HOME that is not called .vfox, a candidate inside its install root"
echo "\$ echo \$VFOX_HOME"
echo "$VFOX_HOME" | tidy
showt vfox add --source ./alpha.lua
showt vfox install -y alpha@1.0.0
echo "\$ ALPHA_FOUND=\$VFOX_HOME/cache/alpha/v-1.0.0/alpha-1.0.0 vfox link --detect --yes alpha"
ALPHA_FOUND=$VFOX_HOME/cache/alpha/v-1.0.0/alpha-1.0.0 runt vfox link --detect --yes alpha
showt vfox list alpha
showt vfox uninstall alpha@1.0.0
showt vfox doctor alpha
