#!/usr/bin/env bash
# probe for version-fox/vfox#1071: `vfox config` accepts any text for legacyVersionFile.strategy and path.mode
. "${PROBE_LIB:?run this through probe/run-probes.sh}"
newcase strategy

# showh CMD...: like show, but the temporary home directory is printed as ~, as in the issue.
showh() {
  printf '$ '
  printf '%s\n' "$*" | sed "s|$HOME|~|g"
  "$@"
  local rc=$?
  echo "[exit $rc]"
  return 0
}

section "the plugin of the issue: alpha.lua reads .alpha-version and logs ctx.strategy to ~/strategy.log"
# The text of the issue, unchanged.
cat >alpha.lua <<'LUA'
PLUGIN = {name="alpha", version="0.0.1", description="demo", author="demo", minRuntimeVersion="0.0.0", legacyFilenames={".alpha-version"}}
function PLUGIN:Available(ctx) return {{version="1.0.0"}, {version="1.1.0"}} end
function PLUGIN:PreInstall(ctx) return {version=ctx.version} end
function PLUGIN:EnvKeys(ctx) return {{key="PATH", value=ctx.path .. "/bin"}} end
-- reads the strategy the way the plugins for .nvmrc and the like do: only the exact names mean something
function PLUGIN:ParseLegacyFile(ctx)
  local f = io.open(ctx.filepath, "r")
  local want = f:read("*a"):gsub("%s+", "")
  f:close()
  local log = io.open(os.getenv("HOME") .. "/strategy.log", "a")
  log:write("ctx.strategy = [" .. tostring(ctx.strategy) .. "]\n")
  log:close()
  if ctx.strategy == "latest_installed" then
    local best
    for _, v in ipairs(ctx.getInstalledVersions()) do
      if v:sub(1, #want) == want and (best == nil or v > best) then best = v end
    end
    if best then return {version = best} end
  end
  return {version = want}   -- "specified", and any text the plugin does not know
end
LUA

section "set up (output not shown, only the exit status)"
vfox add --source ./alpha.lua >/dev/null 2>&1
echo "vfox add --source ./alpha.lua: exit $?"
vfox install -y alpha@1.0.0 alpha@1.1.0 >/dev/null 2>&1
echo "vfox install -y alpha@1.0.0 alpha@1.1.0: exit $?"
echo 1 >.alpha-version
echo "echo 1 > .alpha-version: done"

section "To reproduce"
show vfox config legacyVersionFile.strategy specified
show vfox current alpha
show vfox config legacyVersionFile.strategy latest_installed
show vfox current alpha
show vfox config legacyVersionFile.strategy installed
show vfox config legacyVersionFile.strategy
show vfox current alpha
showh grep strategy "$HOME/.vfox/config.yaml"
showh cat "$HOME/strategy.log"
show vfox config legacyVersionFile.strategy LATEST_INSTALLED
show vfox config path.mode nosuch
show vfox config path.mode
show vfox config legacyVersionFile.enable maybe
show vfox config plugin.http.timeout soon
show vfox config no.such.key x
