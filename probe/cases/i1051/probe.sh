#!/usr/bin/env bash
# probe for version-fox/vfox#1051: a download that answers 200 with an empty body is installed as a 0-byte file and reported as success
. "${PROBE_LIB:?run this through probe/run-probes.sh}"
# One stream, so that the lines of a failing command keep the order in which vfox wrote them.
exec 2>&1
newcase empty-download

# listing DIR: "SIZE bytes  PATH" for every file below DIR (what the issue prints with find -printf), sorted.
listing() {
  if [ -d "$1" ]; then
    (cd "$1" && find . -type f | LC_ALL=C sort | while read -r f; do
      printf '%s bytes  %s\n' "$(wc -c <"$f" | tr -d ' ')" "${f#./}"
    done)
  else
    echo "(no such directory: ${1#"$HOME"/})"
  fi
}

# show_nobar CMD...: like show, but without the progress bar line (it carries a transfer rate that differs on every run).
show_nobar() {
  echo "\$ $*"
  local out rc
  out=$("$@" 2>&1)
  rc=$?
  printf '%s\n' "$out" | grep -v 'Downloading\.\.\.'
  echo "[exit $rc]"
  return 0
}

section "setup: a file srv/content of zero bytes, served on 127.0.0.1:8765"
mkdir srv
: >srv/content
"${PROBE_SRV:?the runner builds srv.go}" -addr 127.0.0.1:8765 -dir "$CASE/srv" -log "$CASE/srv.log" >/dev/null 2>&1 &
SRV_PID=$!
trap 'kill "$SRV_PID" 2>/dev/null' EXIT
waitfor_port 8765 || {
  echo "the test server did not start"
  exit 1
}
echo "ok"

# The plugin of the issue, written out as it is there.
cat >alpha.lua <<'EOF'
PLUGIN = {name="alpha", version="0.0.1", description="demo", author="demo", minRuntimeVersion="0.0.0"}
function PLUGIN:Available(ctx) return {{version="1.0.0"}} end
function PLUGIN:PreInstall(ctx) return {version = ctx.version, url = "http://127.0.0.1:8765/content"} end
function PLUGIN:EnvKeys(ctx) return {{key="PATH", value=ctx.path .. "/bin"}} end
EOF

section "To reproduce"
show vfox add --source ./alpha.lua
show vfox install -y alpha@1.0.0
section "what the server answered to vfox (METHOD PATH STATUS BYTES)"
cat "$CASE/srv.log"
section "files below ~/.vfox/cache/alpha"
listing "$HOME/.vfox/cache/alpha"
show vfox list alpha

section "a second install"
show vfox install -y alpha@1.0.0

section "what vfox says about the installed version"
show vfox doctor --ignore path.not-activated alpha

section "removing it with vfox"
show vfox uninstall alpha@1.0.0
show vfox list alpha
listing "$HOME/.vfox/cache/alpha"

# The comparison the issue makes: a bad status is refused, a non-empty file without an archive suffix is placed as it is.
cat >beta.lua <<'EOF'
PLUGIN = {name="beta", version="0.0.1", description="demo", author="demo", minRuntimeVersion="0.0.0"}
function PLUGIN:Available(ctx) return {{version="403"}, {version="429"}, {version="500"}, {version="tool"}} end
function PLUGIN:PreInstall(ctx)
  local url = "http://127.0.0.1:8765/status/" .. ctx.version
  if ctx.version == "tool" then url = "http://127.0.0.1:8765/tool" end
  return {version = ctx.version, url = url}
end
function PLUGIN:EnvKeys(ctx) return {{key="PATH", value=ctx.path}} end
EOF
section "for comparison: a bad status is refused"
show vfox add --source ./beta.lua
show vfox install -y beta@403
show vfox install -y beta@429
show vfox install -y beta@500
section "files below ~/.vfox/cache/beta after the three refused installs"
listing "$HOME/.vfox/cache/beta"

section "for comparison: a non-empty answer without an archive suffix is placed as a single file"
show_nobar vfox install -y beta@tool
listing "$HOME/.vfox/cache/beta"

section "everything the server was asked (METHOD PATH STATUS BYTES)"
cat "$CASE/srv.log"
