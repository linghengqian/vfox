#!/usr/bin/env bash
# probe for version-fox/vfox#1039: the key of an addition in ctx.sdkInfo differs between the hooks
. "${PROBE_LIB:?run this through probe/run-probes.sh}"
exec 2>&1           # one stream, so the order of the transcript does not depend on the runner
newcase sdkinfo-key

# runsh 'COMMAND': print COMMAND as written, run it with eval (so ~ and pipes work), print the exit status.
runsh() {
  echo "\$ $1"
  eval "$1"
  echo "[exit $?]"
}

# The plugins of the issue, written out as the issue shows them. One portability change: line 10 of the
# issue's plugin is os.execute("mkdir -p ..."); here it has a branch for cmd.exe on the same line, so
# EnvKeys of beta.lua stays on line 14.
cat >alpha.lua <<'LUA'
PLUGIN = {name="alpha", version="0.0.1", description="demo", author="demo", minRuntimeVersion="0.0.0"}
function PLUGIN:Available(ctx) return {{version="1.0.0"}} end
local home = os.getenv("HOME")
local function keys(t) local k = {} for name, _ in pairs(t or {}) do k[#k+1] = name end table.sort(k) return table.concat(k, ",") end
local function log(hook, ctx)
  local f = io.open(home .. "/hooks.log", "a"); f:write(hook .. ": ctx.sdkInfo keys = " .. keys(ctx.sdkInfo) .. "\n"); f:close()
end
function PLUGIN:PreInstall(ctx)
  local base = home .. "/stage-" .. ctx.version        -- local directories are moved into the installation
  if RUNTIME.osType == "windows" then os.execute('mkdir "' .. (base .. "/main/bin"):gsub("/", "\\") .. '" "' .. (base .. "/add/bin"):gsub("/", "\\") .. '" >nul 2>&1') else os.execute("mkdir -p " .. base .. "/main/bin " .. base .. "/add/bin") end
  return {version=ctx.version, url=base .. "/main", addition={{name="extra", version=ctx.version, url=base .. "/add"}}}
end
function PLUGIN:PostInstall(ctx) log("PostInstall", ctx) end
function PLUGIN:EnvKeys(ctx) log("EnvKeys", ctx); return {{key="PATH", value=ctx.path .. "/bin"}} end
function PLUGIN:PreUninstall(ctx) log("PreUninstall", ctx) end
function PLUGIN:Fingerprint(ctx) log("Fingerprint", ctx); return {facts={a="b"}} end
LUA

cat >beta.lua <<'LUA'
PLUGIN = {name="beta", version="0.0.1", description="demo", author="demo", minRuntimeVersion="0.0.0"}
function PLUGIN:Available(ctx) return {{version="1.0.0"}} end
local home = os.getenv("HOME")
local function keys(t) local k = {} for name, _ in pairs(t or {}) do k[#k+1] = name end table.sort(k) return table.concat(k, ",") end
local function log(hook, ctx)
  local f = io.open(home .. "/hooks.log", "a"); f:write(hook .. ": ctx.sdkInfo keys = " .. keys(ctx.sdkInfo) .. "\n"); f:close()
end
function PLUGIN:PreInstall(ctx)
  local base = home .. "/stage-" .. ctx.version        -- local directories are moved into the installation
  if RUNTIME.osType == "windows" then os.execute('mkdir "' .. (base .. "/main/bin"):gsub("/", "\\") .. '" "' .. (base .. "/add/bin"):gsub("/", "\\") .. '" >nul 2>&1') else os.execute("mkdir -p " .. base .. "/main/bin " .. base .. "/add/bin") end
  return {version=ctx.version, url=base .. "/main", addition={{name="extra", version=ctx.version, url=base .. "/add"}}}
end
function PLUGIN:PostInstall(ctx) log("PostInstall", ctx) end
function PLUGIN:EnvKeys(ctx) return {{key="PATH", value=ctx.path .. "/bin"}, {key="PATH", value=ctx.sdkInfo["extra"].path .. "/bin"}} end
function PLUGIN:PreUninstall(ctx) log("PreUninstall", ctx) end
function PLUGIN:Fingerprint(ctx) log("Fingerprint", ctx); return {facts={a="b"}} end
LUA

section "alpha: install, use, doctor, uninstall (the hooks log the keys of ctx.sdkInfo to ~/hooks.log)"
show vfox add --source ./alpha.lua
activate
show vfox install -y alpha@1.0.0
show vfox use -g alpha@1.0.0
show vfox doctor alpha
show vfox uninstall alpha@1.0.0

section "keys of ctx.sdkInfo seen by each hook (the addition is named \"extra\" in PreInstall)"
runsh 'sort -u ~/hooks.log'
# What PostInstall and EnvKeys of alpha saw (only alpha has run so far; beta logs to the same file later).
post=$(grep '^PostInstall:' "$HOME/hooks.log" | sort -u | sed 's/^[A-Za-z]*: ctx.sdkInfo keys = //')
envk=$(grep '^EnvKeys:' "$HOME/hooks.log" | sort -u | sed 's/^[A-Za-z]*: ctx.sdkInfo keys = //')

section "the same addition elsewhere"
runsh 'vfox install -y alpha@1.0.0 && vfox use -g alpha@1.0.0'
runsh 'ls ~/.vfox/cache/alpha/v-1.0.0 | grep add-'
runsh "grep -o '\"name\": \"extra\"' ~/.vfox/cache/alpha/v-1.0.0/.vfox-receipt.json"
runsh "vfox info alpha@1.0.0 --json | grep -m1 '\"name\": \"add-'"
runsh 'ls ~/.vfox/sdks | grep add-'

section "beta: EnvKeys reads ctx.sdkInfo['extra'], as howto.md shows for ctx.sdkInfo['sdk-name']"
show vfox add --source ./beta.lua
show vfox install -y beta@1.0.0
show vfox use -g beta@1.0.0
show vfox doctor beta

section "result"
echo "alpha, PostInstall sees: $post"
echo "alpha, EnvKeys sees:     $envk"
if [ "$post" = "$envk" ]; then
  echo "NOT REPRODUCED: both hooks see the same keys"
else
  echo "REPRODUCED: the key of the addition depends on the hook"
fi
