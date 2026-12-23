#!/usr/bin/env bash
# probe for version-fox/vfox#1018: `vfox exec` on Unix takes the first non-directory on PATH, even without execute permission
# platforms: linux macos
. "${PROBE_LIB:?run this through probe/run-probes.sh}"
newcase demo

# showsh 'LINE': like show, for a line that starts with a variable assignment; prints the line as written.
showsh() {
  printf '$ %s\n' "$1"
  eval "$1"
  printf '[exit %s]\n' "$?"
}

section "version"
show vfox --version

section "setup: test plugin alpha.lua of the issue, alpha 1.0.0, 1.1.0 and 2.0.0 installed"
cat >alpha.lua <<'LUA'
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
vfox add --source ./alpha.lua >/dev/null 2>&1
echo "[add exit $?]"
vfox install -y alpha@1.0.0 alpha@1.1.0 alpha@2.0.0 >/dev/null 2>&1
echo "[install exit $?]"
show vfox exec alpha@1.1.0 -- alphatool

section "a file without execute permission in front of an executable one"
mkdir d1 d2
printf '#!/bin/sh\necho "I am d1/foo (mode 644)"\n' >d1/foo
chmod 644 d1/foo
printf '#!/bin/sh\necho "I am d2/foo (mode 755)"\n' >d2/foo
chmod 755 d2/foo
export PATH=$PWD/d1:$PWD/d2:$PATH
show foo
show env foo
show vfox exec alpha@1.1.0 -- foo

section "a file that has an execute bit, but not for its owner (mode 010)"
printf '#!/bin/sh\necho "I am d1/baz (mode 010)"\n' >d1/baz
chmod 010 d1/baz
printf '#!/bin/sh\necho "I am d2/baz (mode 755)"\n' >d2/baz
chmod 755 d2/baz
show baz
show vfox exec alpha@1.1.0 -- baz

section "a data file in the SDK directory with the name of a system command"
G=~/.vfox/cache/alpha/v-1.1.0/alpha-1.1.0
echo "just data, not a program" >"$G/bin/date"
show vfox exec alpha@1.1.0 -- date +%Y
# the year is replaced so that the transcript does not change from year to year
printf '$ %s\n' 'PATH="$G/bin:$PATH" date +%Y'
year=$(PATH="$G/bin:$PATH" date +%Y)
rc=$?
case $year in
  20[0-9][0-9]) echo "<year>" ;;
  *) echo "$year" ;;
esac
echo "[exit $rc]"

section "a directory with the name of the command in front (stated under the output in the issue)"
mkdir d1/bar
printf '#!/bin/sh\necho "I am d2/bar"\n' >d2/bar
chmod 755 d2/bar
show bar
show vfox exec alpha@1.1.0 -- bar

section "extra: the SDK's own tool loses its execute bit, an executable of that name is later on PATH"
printf '#!/bin/sh\necho "I am d2/alphatool"\n' >d2/alphatool
chmod 755 d2/alphatool
chmod 644 "$G/bin/alphatool"
showsh 'PATH="$G/bin:$PATH" alphatool'
show vfox exec alpha@1.1.0 -- alphatool
