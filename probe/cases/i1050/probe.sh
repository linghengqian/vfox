#!/usr/bin/env bash
# probe for version-fox/vfox#1050: an empty `Available` result is cached for 12 hours, so `vfox search` keeps saying "no available version"
. "${PROBE_LIB:?run this through probe/run-probes.sh}"
newcase empty-available
# plain text in the transcript: no colour codes from vfox's printer
NO_COLOR=1
export NO_COLOR

section "the demo plugin of the issue (alpha.lua)"
cat >alpha.lua <<'EOF'
PLUGIN = {name="alpha", version="0.0.1", description="demo", author="demo", minRuntimeVersion="0.0.0"}
function PLUGIN:Available(ctx)
  -- stands for a release index that answered, but with no usable versions (a blocked request, an error page)
  local f = io.open(os.getenv("HOME") .. "/index-is-down", "r")
  if f then f:close(); return {} end
  return {{version="1.0.0"}, {version="1.1.0"}}
end
function PLUGIN:PreInstall(ctx) return {version=ctx.version} end
function PLUGIN:EnvKeys(ctx) return {{key="PATH", value=ctx.path .. "/bin"}} end
EOF
show vfox add --source ./alpha.lua

section "the index answers without versions: the hook returns {}"
echo '$ touch ~/index-is-down'
touch ~/index-is-down
show vfox search alpha

section "the index is back: the hook would now return two versions"
echo '$ rm ~/index-is-down'
rm ~/index-is-down
show vfox search alpha
echo '$ vfox --debug search alpha 2>&1 | grep -i "cache"'
vfox --debug search alpha 2>&1 | grep -i "cache"

section "delete the cache file: the hook runs again"
echo '$ rm ~/.vfox/plugin/alpha/.available.cache'
rm ~/.vfox/plugin/alpha/.available.cache
show vfox search alpha
