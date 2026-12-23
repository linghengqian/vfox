#!/usr/bin/env bash
# probe for version-fox/vfox#1046: four messages name the wrong thing or repeat themselves
. "${PROBE_LIB:?run this through probe/run-probes.sh}"
newcase msgs

esc=$(printf '\033')

# showq CMD...: like show, with stderr merged into stdout in order, colours removed, the vfox home written as ~
# (the temporary directory differs on every run and every OS) and the number of the probe file masked.
showq() {
  echo "\$ $*"
  "$@" >"$PROBE_TMP/out.txt" 2>&1
  local rc=$?
  sed -e "s/${esc}\[[0-9;?]*[a-zA-Z]//g" \
    -e 's|[^[:space:]"]*[/\\]\.vfox[/\\]|~/.vfox/|g' \
    -e 's|\.vfox-write-check-[0-9]*|.vfox-write-check-N|g' "$PROBE_TMP/out.txt"
  echo "[exit $rc]"
  return 0
}

# setup CMD...: a step that only prepares the case; it says something only when it fails.
setup() {
  "$@" >"$PROBE_TMP/setup.txt" 2>&1 || {
    echo "setup failed: $*"
    cat "$PROBE_TMP/setup.txt"
  }
}

# The three demo plugins of the issue, as it shows them, in the project directory.
cat >bad.lua <<'LUA'
PLUGIN = {name="bad", version="0.0.1", description="demo", author="demo", minRuntimeVersion="0.0.0"}
function PLUGIN:Available(ctx) return "oops" end
function PLUGIN:PreInstall(ctx) return {version=ctx.version} end
function PLUGIN:EnvKeys(ctx) return {{key="PATH", value=ctx.path .. "/bin"}} end
LUA
cat >good.lua <<'LUA'
PLUGIN = {name="good", version="0.0.1", description="demo", author="demo", minRuntimeVersion="0.0.0"}
function PLUGIN:Available(ctx) return {{version="1.0.0"}} end
function PLUGIN:PreInstall(ctx) return {version=ctx.version} end
function PLUGIN:EnvKeys(ctx) return {{key="PATH", value=ctx.path .. "/bin"}} end
LUA
if [ "$PROBE_OS" = windows ]; then
  # cmd.exe has no `mkdir -p`: the same plugin (name crystal, one version 1.4.0) from the shared helper.
  fakeplugin crystal 1.4.0
  cp "$CASE/crystal.lua" ./crystal.lua
else
  cat >crystal.lua <<'LUA'
PLUGIN = {name="crystal", version="0.0.1", description="demo", author="demo", minRuntimeVersion="0.0.0"}
function PLUGIN:Available(ctx) return {{version="1.4.0"}} end
function PLUGIN:PreInstall(ctx) return {version=ctx.version} end
function PLUGIN:PostInstall(ctx) os.execute("mkdir -p '" .. ctx.sdkInfo["crystal"].path .. "/bin'") end
function PLUGIN:EnvKeys(ctx) return {{key="PATH", value=ctx.path .. "/bin"}} end
LUA
fi

# setup of the issue (quiet): bad and good added, then good's Lua breaks
setup vfox add --source ./bad.lua
setup vfox add --source ./good.lua
echo 'error("this plugin cannot be loaded")' >> ~/.vfox/plugin/good/main.lua

section "1. search wraps an error that already has the prefix"
showq vfox search bad
showq vfox search good
showq vfox list good

section "2. an SDK added under an alias"
setup vfox add --alias cry --source ./crystal.lua
showq vfox install -y cry@1.4.0

section "3. remove a plugin that is not added"
showq vfox remove nosuch -y

section "4. migrate to a directory that does not exist"
# As root (or where / is writable) this would really migrate the install root, so it is skipped there.
if [ -w / ]; then
  echo "skipped: / is writable here, vfox migrate would create /nonexistent/dir/x"
else
  showq vfox migrate /nonexistent/dir/x
fi
