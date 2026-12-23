#!/usr/bin/env bash
# probe for version-fox/vfox#1003: `vfox doctor <sdk>@<version>` prints "No problems found." (exit 0) for a version that is not installed
. "${PROBE_LIB:?run this through probe/run-probes.sh}"
newcase doctor-named-version

# The test plugin of the issue. The lines for every OS but Windows are the issue's own; the Windows
# branch writes alphatool.cmd instead, because there is no mkdir -p, chmod or #!/bin/sh there.
cat >"$CASE/alpha.lua" <<'LUA'
PLUGIN = {name="alpha", version="0.0.1", description="demo", author="demo", minRuntimeVersion="0.0.0"}
function PLUGIN:Available(ctx) return {{version="1.0.0"}, {version="1.1.0"}, {version="2.0.0"}} end
function PLUGIN:PreInstall(ctx) return {version=ctx.version} end
function PLUGIN:PostInstall(ctx)
  local bin = ctx.sdkInfo["alpha"].path .. "/bin"
  if RUNTIME.osType == "windows" then
    os.execute('mkdir "' .. bin:gsub("/", "\\") .. '" >nul 2>&1')
    local w = assert(io.open(bin .. "/alphatool.cmd", "wb"))
    w:write("@echo off\r\necho alphatool " .. ctx.sdkInfo["alpha"].version .. "\r\n")
    w:close()
    return
  end
  os.execute("mkdir -p '" .. bin .. "'")
  local f = assert(io.open(bin .. "/alphatool", "w"))
  f:write("#!/bin/sh\necho alphatool " .. ctx.sdkInfo["alpha"].version .. "\n")
  f:close()
  os.execute("chmod +x '" .. bin .. "/alphatool'")
end
function PLUGIN:EnvKeys(ctx) return {{key="PATH", value=ctx.path .. "/bin"}} end
LUA

section "setup: plugin alpha, alpha@1.0.0 alpha@1.1.0 alpha@2.0.0 installed, vfox activated in this shell"
vfox add --source "$CASE/alpha.lua" >/dev/null 2>&1
echo "[vfox add exit $?]"
vfox install -y alpha@1.0.0 alpha@1.1.0 alpha@2.0.0 >/dev/null 2>&1
echo "[vfox install exit $?]"
activate
show vfox list alpha

section "to reproduce"
show vfox doctor alpha@1.1.0
show rm ~/.vfox/cache/alpha/v-1.1.0/alpha-1.1.0/bin/alphatool*
show vfox doctor alpha@1.1.0
show vfox doctor alpha@1.1
show vfox doctor alpha@9.9.9
show vfox doctor --json alpha@typo

section "the other commands refuse the same names"
show vfox include-path alpha@9.9.9
show vfox lib-path alpha@9.9.9
show vfox include-path alpha@1.1
show vfox uninstall alpha@9.9.9
show vfox info --json alpha@9.9.9
show vfox doctor nosuchsdk@1.0.0

section "a version that was uninstalled"
show vfox uninstall alpha@2.0.0
show vfox doctor alpha@2.0.0

section "states that have a finding today (a fix must keep them)"
# an interrupted installation, a directory with no runtime in it, a link whose target is gone
touch ~/.vfox/cache/alpha/.v-3.0.0.installing
mkdir -p ~/.vfox/cache/alpha/v-4.0.0
mkdir -p "$CASE/ext/bin"
if [ "$PROBE_OS" = windows ]; then
  printf '@echo off\r\necho ext\r\n' >"$CASE/ext/bin/alphatool.cmd"
else
  printf '#!/bin/sh\necho ext\n' >"$CASE/ext/bin/alphatool"
  chmod +x "$CASE/ext/bin/alphatool"
fi
show vfox link alpha@ext "$CASE/ext"
rm -rf "$CASE/ext"
show vfox doctor alpha@3.0.0
show vfox doctor alpha@4.0.0
show vfox doctor alpha@ext
