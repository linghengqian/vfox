#!/usr/bin/env bash
# probe for version-fox/vfox#1025: vfox install, add, update and available have no network timeout: a server that goes quiet hangs them forever
. "${PROBE_LIB:?run this through probe/run-probes.sh}"

# Differences from the issue text:
#  * stall.py is replaced by srv (srv.go next to this file: a stdlib-only Go server that does the same, headers and
#    100 body bytes, then silence), because the container has no python3;
#  * `timeout 30 vfox ...` is replaced by `limited`, which stops the command after 10 s (install) or 8 s (the
#    others): macOS has no timeout(1) and the whole probe must finish within a minute. The limits of the issue
#    (3 s and 5 s) are configured as in the issue, so a vfox that honours them returns well before the probe
#    stops it;
#  * `vfox update` is an extra case: the title names it, "To reproduce" does not run it.

PORT=18080

# limited SECONDS CMD...: run CMD and stop it when it is still running after SECONDS.
# Sets LIMITED_RESULT to "hangs" (it had to be stopped) or "returns".
limited() {
  local secs=$1 pid i=0
  shift
  echo "\$ $*    (stopped after ${secs}s if it is still running)"
  "$@" &
  pid=$!
  while [ "$i" -lt "$secs" ] && kill -0 "$pid" 2>/dev/null; do
    sleep 1
    i=$((i + 1))
  done
  if kill -0 "$pid" 2>/dev/null; then
    kill "$pid" 2>/dev/null
    wait "$pid" 2>/dev/null
    echo "[still running after ${secs}s: stopped by the probe]"
    LIMITED_RESULT=hangs
  else
    wait "$pid"
    echo "[exit $?]"
    LIMITED_RESULT=returns
  fi
}

newcase stall

section "1. a server that sends the headers and 100 body bytes, then goes quiet (python3 stall.py &)"
"${PROBE_SRV:?the runner builds srv.go}" -addr 127.0.0.1:$PORT -mode stall &
SRV_PID=$!
if waitfor_port $PORT; then echo "listening on 127.0.0.1:$PORT"; else echo "the stall server did not start"; fi

section "2. a plugin whose PreInstall returns that URL"
cat > stall.lua <<'LUA'
PLUGIN = {name = "stall", version = "0.0.1", description = "demo", author = "demo", minRuntimeVersion = "0.0.0"}
function PLUGIN:Available(ctx) return {{version = "1.0.0"}} end
function PLUGIN:PreInstall(ctx) return {version = "1.0.0", url = "http://127.0.0.1:18080/stall-1.0.0.tar.gz"} end
function PLUGIN:EnvKeys(ctx) return {} end
LUA
show vfox add --source ./stall.lua
show vfox config plugin.http.timeout 3s
show vfox config plugin.http.downloadTimeout 5s

section "3. install it (the issue stops it after 30 s)"
limited 10 vfox install -y stall@1.0.0
R_INSTALL=$LIMITED_RESULT

section "4. the registry commands, with the registry pointed at the same server (the issue stops them after 15 s)"
show vfox config registry.address http://127.0.0.1:$PORT
limited 8 vfox available
R_AVAILABLE=$LIMITED_RESULT
limited 8 vfox add somesdk
R_ADD=$LIMITED_RESULT

section "5. extra, not in the issue: vfox update of the added plugin asks the registry too"
limited 8 vfox update stall
R_UPDATE=$LIMITED_RESULT

section "summary: does the command return, or is it still running when the probe stops it?"
echo "vfox install -y stall@1.0.0    $R_INSTALL"
echo "vfox available                 $R_AVAILABLE"
echo "vfox add somesdk               $R_ADD"
echo "vfox update stall              $R_UPDATE"

kill "$SRV_PID" 2>/dev/null
wait "$SRV_PID" 2>/dev/null
exit 0
