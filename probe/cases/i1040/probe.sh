#!/usr/bin/env bash
# probe for version-fox/vfox#1040: config.yaml accepts a bare number, a boolean or an empty cache.availableHookDuration
. "${PROBE_LIB:?run this through probe/run-probes.sh}"
newcase cacheduration

# alpha.lua exactly as in the issue
cat > ./alpha.lua <<'LUA'
PLUGIN = {name="alpha", version="0.0.1", description="demo", author="demo", minRuntimeVersion="0.0.0"}
function PLUGIN:Available(ctx)
  local f = io.open(os.getenv("HOME") .. "/avail-calls", "a"); f:write("x\n"); f:close()
  return {{version="1.0.0"}}
end
function PLUGIN:PreInstall(ctx) return {version=ctx.version} end
function PLUGIN:EnvKeys(ctx) return {{key="PATH", value=ctx.path .. "/bin"}} end
LUA

# vfox colours its output even when it is not a terminal; the transcript is plain text.
ESC=$(printf '\033')
plain() { sed "s/${ESC}\[[0-9;]*m//g"; }

section "add the plugin"
show vfox add --source ./alpha.lua 2>&1 | plain

# Same helpers as the issue. Changes for portability only: wc pads its number on macOS, and bash
# prints a failed "< file" redirection before 2>/dev/null takes effect, so test for the file first.
calls() { if [ -f ~/avail-calls ]; then wc -l < ~/avail-calls | tr -d ' '; else echo 0; fi; }
try() {   # try 'VALUE AS WRITTEN IN YAML'
  rm -f ~/avail-calls ~/.vfox/plugin/alpha/.available.cache
  printf 'cache:\n  availableHookDuration: %s\n' "$1" > ~/.vfox/config.yaml
  vfox search alpha >/dev/null 2>&1; vfox search alpha >/dev/null 2>&1; vfox search alpha >/dev/null 2>&1
  printf '%-34s vfox config prints [%s]   hook ran %s times for 3 searches\n' \
    "availableHookDuration: $1" "$(vfox config cache.availableHookDuration 2>&1 | head -1)" "$(calls)"
}

section "config.yaml with each value: what vfox config prints, how often the hook ran for 3 searches"
try 12h; try 3600; try 24; try -5; try 1.5; try true; try ''
rm -f ~/avail-calls ~/.vfox/plugin/alpha/.available.cache
printf 'cache: {}\n' > ~/.vfox/config.yaml
vfox search alpha >/dev/null 2>&1; vfox search alpha >/dev/null 2>&1; vfox search alpha >/dev/null 2>&1
printf '%-34s vfox config prints [%s]   hook ran %s times for 3 searches\n' "cache: {}" "$(vfox config cache.availableHookDuration 2>&1 | head -1)" "$(calls)"
rm -f ~/.vfox/config.yaml

section "vfox config refuses the same values"
for v in 3600 24 -5 1.5 true; do
  show vfox config cache.availableHookDuration -- "$v"
done
