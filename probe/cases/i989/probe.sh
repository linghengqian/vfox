#!/usr/bin/env bash
# probe for version-fox/vfox#989: vfox update --all exits 0 when plugin updates fail, and prints the failures on stdout
. "${PROBE_LIB:?run this through probe/run-probes.sh}"
# One stream, so that the lines of stdout and stderr keep the order in which vfox wrote them; no colour codes.
exec 2>&1
export NO_COLOR=1
newcase update-all

# A registry that lists no plugins: every request is answered with 404, which is what the real registry
# answers for alpha.json and beta.json. It keeps the probe off the network and the transcript the same
# on every OS. srv.go (next to this file) prints "listening HOST:PORT" and exits by itself after 120 s.
"${PROBE_SRV:?the runner builds srv.go}" -addr 127.0.0.1:0 >"$CASE/srv.out" 2>&1 &
SRV_PID=$!
trap 'kill "$SRV_PID" 2>/dev/null' EXIT
ADDR=
i=0
while [ "$i" -lt 50 ]; do
  ADDR=$(sed -n 's/^listening //p' "$CASE/srv.out" 2>/dev/null | tr -d '\r')
  if [ -n "$ADDR" ]; then break; fi
  sleep 0.2 2>/dev/null || sleep 1
  i=$((i + 1))
done
if [ -z "$ADDR" ]; then
  echo "probe: the local registry did not start" >&2
  exit 2
fi
vfox config registry.address "http://$ADDR" >/dev/null

section "vfox version"
show vfox --version

section "To reproduce: two plugins added from local files"
cat >alpha.lua <<'EOF'
PLUGIN = {name="alpha", version="0.0.1", description="demo", author="demo", minRuntimeVersion="0.0.0"}
function PLUGIN:Available(ctx) return {{version="1.0.0"}} end
function PLUGIN:PreInstall(ctx) return {version=ctx.version} end
function PLUGIN:EnvKeys(ctx) return {{key="PATH", value=ctx.path .. "/bin"}} end
EOF
sed 's/alpha/beta/g' alpha.lua >beta.lua
show vfox add --source ./alpha.lua
show vfox add --source ./beta.lua

section "To reproduce: update one plugin, then all"
show vfox update alpha
show vfox update --all
echo '$ vfox update --all 2>/dev/null | grep -c failed    # the failure lines are on stdout'
vfox update --all 2>/dev/null | grep -c failed

section "The same runs with the two streams kept apart"
vfox update alpha >"$CASE/one.out" 2>"$CASE/one.err"
echo "update alpha:    exit $?   stdout lines with 'failed': $(grep -c failed "$CASE/one.out")   stderr lines: $(grep -c . "$CASE/one.err")"
vfox update --all >"$CASE/all.out" 2>"$CASE/all.err"
echo "update --all:    exit $?   stdout lines with 'failed': $(grep -c failed "$CASE/all.out")   stderr lines: $(grep -c . "$CASE/all.err")"

section "For comparison: vfox add a b (two names the registry does not have)"
show vfox add a b
echo '$ vfox add a b 2>/dev/null | grep -c failed'
vfox add a b 2>/dev/null | grep -c failed

section "Registry unreachable (the error text after the URL depends on the OS)"
vfox config registry.address http://127.0.0.1:9 >/dev/null
vfox update --all >"$CASE/down.out" 2>"$CASE/down.err"
echo "update --all:    exit $?   stderr lines: $(grep -c . "$CASE/down.err")"
sed 's|^\(.*Get "\)[^"]*\(": \).*|\1<URL>\2...|' "$CASE/down.out"
vfox update alpha >"$CASE/down1.out" 2>"$CASE/down1.err"
echo "update alpha:    exit $?   stderr lines: $(grep -c . "$CASE/down1.err")"
sed 's|^\(.*Get "\)[^"]*\(": \).*|\1<URL>\2...|' "$CASE/down1.err"
