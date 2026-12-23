#!/usr/bin/env bash
# probe for version-fox/vfox#1035: `vfox search <plugin-not-added>` in a non-interactive shell advises -y, which search does not accept
. "${PROBE_LIB:?run this through probe/run-probes.sh}"

newcase notadded
# No colour codes in the transcript (vfox add colours its output when NO_COLOR is not set).
export NO_COLOR=1

# The demo plugin of section 4. Its Available hook shows the arguments it is given.
cat >argsplug.lua <<'LUA'
PLUGIN = {name="argsplug", version="0.0.1", description="demo", author="demo", minRuntimeVersion="0.0.0"}
function PLUGIN:Available(ctx)
  return {{version="1.0.0", note="args=" .. table.concat(ctx.args, ",")}}
end
function PLUGIN:PreInstall(ctx) return {version=ctx.version} end
function PLUGIN:EnvKeys(ctx) return {} end
LUA

section "vfox"
show vfox --version

# stdin is /dev/null and stdout is a pipe, so vfox takes its non-interactive branch. stderr goes
# through the pipe as well, so that the transcript has the error text where a terminal shows it.
section "1. an empty HOME, no plugin named notadded"
show vfox search notadded </dev/null 2>&1 | cat
show vfox search -y notadded </dev/null 2>&1 | cat
show vfox search notadded -y </dev/null 2>&1 | cat

section "2. the help of search lists no -y; the help of install does"
show vfox search --help
echo '$ vfox install --help | grep -e --yes'
vfox install --help 2>&1 | grep -e '--yes'

section "3. for comparison: install takes -y, and gives the same advice"
show vfox install notadded@1.0.0 </dev/null 2>&1 | cat

section "4. with the plugin added, -y after the SDK name is an argument of its Available hook"
show vfox add --source ./argsplug.lua
show vfox search argsplug </dev/null 2>&1 | cat
show vfox search argsplug -y </dev/null 2>&1 | cat
show vfox search -y argsplug </dev/null 2>&1 | cat
