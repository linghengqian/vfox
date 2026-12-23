#!/usr/bin/env bash
# probe for version-fox/vfox#1049: a caught Lua error (pcall) disconnects closures created earlier in the same hook
. "${PROBE_LIB:?run this through probe/run-probes.sh}"
newcase pcall-upvalue

# The demo plugin of the issue, written out as the issue shows it.
cat >probe.lua <<'LUA'
PLUGIN = {name="probe", version="0.0.1", description="demo", author="demo", minRuntimeVersion="0.0.0"}
function PLUGIN:Available(ctx)
    local flag = false
    local function check() return flag end        -- a closure created BEFORE the caught error
    pcall(function() error("boom") end)           -- an ordinary, caught error
    flag = true                                   -- the function assigns the local the closure captured
    local seen_by_check = check()
    local direct = flag                           -- reading the local directly
    return {{version = "direct-" .. tostring(direct)}, {version = "closure-" .. tostring(seen_by_check)}}
end
function PLUGIN:PreInstall(ctx) return {version = ctx.version} end
function PLUGIN:EnvKeys(ctx) return {{key = "PATH", value = ctx.path}} end
LUA

# probe2.lua: the same file with name="probe2" and the pcall(...) line deleted.
sed -e 's/name="probe"/name="probe2"/' -e '/pcall(/d' probe.lua >probe2.lua

section "plugin source: the lines that differ between probe.lua and probe2.lua"
diff probe.lua probe2.lua
echo "[diff exit $?]"

section "add the plugins"
show vfox add --source ./probe.lua
show vfox add --source ./probe2.lua

section "vfox search probe (the hook catches one error with pcall)"
show vfox search probe

section "the same plugin without the pcall line"
show vfox search probe2

# Not in the issue: the same hook through `vfox plugin run`, which needs no `vfox add` and no terminal check.
section "vfox plugin run: the plugin as main.lua, no vfox add"
mkdir plug
cp probe.lua plug/main.lua
show vfox plugin run ./plug Available --json
