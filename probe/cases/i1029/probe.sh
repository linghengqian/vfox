#!/usr/bin/env bash
# probe for version-fox/vfox#1029: vfox install into an existing, read-only SDK directory says "no such file or directory"
# platforms: linux macos
. "${PROBE_LIB:?run this through probe/run-probes.sh}"

# Permission bits do not stop root, so there is nothing to show as root.
if [ "$(id -u)" = 0 ]; then
  echo "SKIP: run as an ordinary user, root ignores the permission bits of directories"
  exit 0
fi

newcase readonly-root

# Whatever happens below, leave a tree that the runner can delete.
trap 'chmod -R u+w "$HOME/.vfox/cache" 2>/dev/null' EXIT

# The transcript shows the home directory as ~ and has no colour codes.
ESC=$(printf '\033')
HOME_LOGICAL=$HOME
HOME_PHYSICAL=$(cd "$HOME" && pwd -P)
clean() {
  sed -e "s/${ESC}\[[0-9;]*[A-Za-z]//g" -e "s#$HOME_PHYSICAL#~#g" -e "s#$HOME_LOGICAL#~#g"
}

# runq CMD...: like show, but stdout and stderr are printed one after the other, because the issue is
# partly about which of the two carries the reason.
runq() {
  echo "\$ $*"
  "$@" >"$CASE/stdout.txt" 2>"$CASE/stderr.txt"
  rc=$?
  echo "--- stdout"
  clean <"$CASE/stdout.txt"
  echo "--- stderr"
  clean <"$CASE/stderr.txt"
  echo "--- exit $rc"
}

# modes DIR...: the permission bits of each directory, then its path below ~
modes() {
  for d in "$@"; do
    printf '%s %s\n' "$(ls -ld "$HOME/$d" | cut -c1-10)" "~/$d"
  done
}

# The test plugin of the issue, alpha.lua, as the issue shows it; beta.lua is the same with every alpha
# replaced by beta. Both are in the current directory, as ./alpha.lua in the issue.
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
sed 's/alpha/beta/g' alpha.lua >beta.lua

section "two plugins, and alpha@1.1.0 installed while the install root is writable"
runq vfox add --source ./alpha.lua
runq vfox add --source ./beta.lua
runq vfox install -y alpha@1.1.0

section "the install root is read-only for this user"
echo '$ chmod -R a-w ~/.vfox/cache'
chmod -R a-w "$HOME/.vfox/cache"
echo "[exit $?]"
echo '$ ls -ld ~/.vfox/cache ~/.vfox/cache/alpha'
modes .vfox/cache .vfox/cache/alpha

section "alpha@1.0.0: the SDK directory exists, the version is new"
runq vfox install -y alpha@1.0.0

section "beta@1.0.0, for comparison: there is no directory for beta yet"
runq vfox install -y beta@1.0.0

section "clean up"
echo '$ chmod -R u+w ~/.vfox/cache'
chmod -R u+w "$HOME/.vfox/cache"
echo "[exit $?]"
