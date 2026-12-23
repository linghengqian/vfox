#!/usr/bin/env bash
# probe for version-fox/vfox#1022: the Lua http module drops a Host header (http.get, http.head, http.download_file)
. "${PROBE_LIB:?run this through probe/run-probes.sh}"
newcase host-header

# The server of the issue (srv.py) is replaced by srv.go, which prints the same line for each request:
#   METHOD PATH | Host: <Host it received> | X-One: <X-One it received>
PORT=18082
SRV_PID=
SRV_UP=
"${PROBE_SRV:?the runner builds srv.go}" -addr "127.0.0.1:$PORT" -log "$CASE/srv.log" -ttl 50s >"$CASE/srv.err" 2>&1 &
SRV_PID=$!
disown "$SRV_PID" 2>/dev/null
if waitfor_port "$PORT" && [ -f "$CASE/srv.log" ] && kill -0 "$SRV_PID" 2>/dev/null; then
  SRV_UP=1
else
  echo "skipped: the local server did not start on 127.0.0.1:$PORT"
  cat "$CASE/srv.err" 2>/dev/null
fi

# served: what the server received since the last call, then forget it.
served() {
  echo "--- the server received:"
  cat "$CASE/srv.log"
  : >"$CASE/srv.log"
}

if [ -n "$SRV_UP" ]; then
  section "1. the issue's To reproduce: get, head and download_file with Host and X-One"
  # Same plugin as in the issue; only the file of download_file is relative to the project directory
  # (the issue writes /tmp/dl.bin), so that the probe writes below $PROBE_TMP.
  cat >hh.lua <<'LUA'
PLUGIN = {name = "hh", version = "0.0.1", description = "demo", author = "demo", minRuntimeVersion = "0.0.0"}
local http = require("http")
function PLUGIN:Available(ctx)
  local hdr = {["Host"] = "example.test", ["X-One"] = "1"}
  local r = http.get({url = "http://127.0.0.1:18082/echo?via=get", headers = hdr})
  local h = http.head({url = "http://127.0.0.1:18082/echo?via=head", headers = hdr})
  local err = http.download_file({url = "http://127.0.0.1:18082/echo?via=download_file", headers = hdr}, "dl.bin")
  return {{version = "1.0.0"}}
end
function PLUGIN:PreInstall(ctx) return {version = "1.0.0"} end
function PLUGIN:EnvKeys(ctx) return {} end
LUA
  show vfox add --source ./hh.lua
  show vfox search hh --no-cache
  served

  section "2. the same for the headers that PreInstall returns (the archive download of vfox install)"
  # The variant that the issue says it did not run.
  cat >hd.lua <<'LUA'
PLUGIN = {name = "hd", version = "0.0.1", description = "demo", author = "demo", minRuntimeVersion = "0.0.0"}
function PLUGIN:Available(ctx) return {{version = "1.0.0"}} end
function PLUGIN:PreInstall(ctx)
  return {
    version = "1.0.0",
    url = "http://127.0.0.1:18082/echo?via=pre_install_headers",
    headers = {["Host"] = "example.test", ["X-One"] = "1"},
  }
end
function PLUGIN:EnvKeys(ctx) return {} end
LUA
  show vfox add --source ./hd.lua
  echo '$ vfox install -y hd@1.0.0   (output not shown: progress bar and temporary paths)'
  vfox install -y hd@1.0.0 >"$CASE/install.out" 2>&1
  echo "[exit $?]"
  served

  section "3. control: a client that does send Host (a raw request over /dev/tcp)"
  if (exec 3<>"/dev/tcp/127.0.0.1/$PORT") 2>/dev/null; then
    exec 3<>"/dev/tcp/127.0.0.1/$PORT"
    printf 'GET /echo?via=raw HTTP/1.1\r\nHost: example.test\r\nX-One: 1\r\nConnection: close\r\n\r\n' >&3
    cat <&3 >/dev/null
    exec 3<&-
    served
  else
    echo "skipped: no /dev/tcp in this bash"
  fi
fi

kill "$SRV_PID" 2>/dev/null
