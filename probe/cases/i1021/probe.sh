#!/usr/bin/env bash
# probe for version-fox/vfox#1021: an archive that a server labels Content-Encoding: gzip is saved decoded
. "${PROBE_LIB:?run this through probe/run-probes.sh}"

# srv.go (next to this file) is the demo server: it adds "Content-Encoding: gzip" to every .tar.gz, except below
# /plain/ (the control), and it logs the Accept-Encoding of each request. The runner builds it and sets PROBE_SRV.
SRV=${PROBE_SRV:?the runner builds srv.go}
PORT=18081
BASE=http://127.0.0.1:$PORT

newcase ce

ESC=$(printf '\033')
# clean: vfox's output without colours, without the frames of the progress bar (which carry speeds and
# timings) and without the parts that differ from run to run.
clean() {
  tr '\r' '\n' | sed \
    -e "s/${ESC}\[[0-9;?]*[A-Za-z]//g" \
    -e '/\/s)/d' \
    -e '/^[ ]*$/d' \
    -e "s|$HOME|\$HOME|g" \
    -e 's/\.download-[0-9]*/.download-N/g' \
    -e 's/[0-9a-f]\{64\}/<sha256>/g'
}
# showc CMD...: like show, but the output goes through clean.
showc() {
  echo "\$ $*"
  "$@" >"$CASE/out.txt" 2>&1
  local rc=$?
  clean <"$CASE/out.txt"
  echo "[exit $rc]"
}
sha256_of() {
  if command -v sha256sum >/dev/null 2>&1; then
    sha256sum "$1" | cut -d' ' -f1
  else
    shasum -a 256 "$1" | cut -d' ' -f1
  fi
}
size() { wc -c <"$1" | tr -d ' '; }
# kind FILE: gzip data or a plain tar, by the first two bytes (the stand-in for `file -b`).
kind() {
  if [ "$(head -c 2 "$1" | od -An -tx1 | tr -d ' \n')" = 1f8b ]; then echo "gzip data"; else echo "tar archive, not compressed"; fi
}
# rawget URL OUT [--compressed]: curl when there is one, else the client mode of srv (same behaviour).
rawget() {
  local url=$1 out=$2
  shift 2
  if command -v curl >/dev/null 2>&1; then
    if [ $# -gt 0 ]; then
      echo "\$ curl -s $* -o $out $url"
      curl -s "$@" -o "$out" "$url"
    else
      echo "\$ curl -s -o $out $url"
      curl -s -o "$out" "$url"
    fi
  else
    if [ $# -gt 0 ]; then
      echo "\$ srv -get $url -o $out -compressed   # no curl on this machine; srv saves the body like curl --compressed"
      "$SRV" -get "$url" -o "$out" -compressed
    else
      echo "\$ srv -get $url -o $out   # no curl on this machine; srv saves the body like curl"
      "$SRV" -get "$url" -o "$out"
    fi
  fi
  echo "[exit $?]"
}

section "the demo archive (a .tar.gz) and a server that adds Content-Encoding: gzip to it"
mkdir -p srv/plain pay/sdk/bin
printf '#!/bin/sh\necho hi\n' >pay/sdk/bin/hi && chmod +x pay/sdk/bin/hi
touch -t 202001010000 pay/sdk/bin/hi pay/sdk/bin pay/sdk pay
tar -C pay -czf srv/sdk.tar.gz sdk
cp srv/sdk.tar.gz srv/plain/sdk.tar.gz
echo "srv/sdk.tar.gz: $(kind srv/sdk.tar.gz), $(size srv/sdk.tar.gz) bytes"
: >"$CASE/server.log"
"$SRV" -addr 127.0.0.1:$PORT -dir "$CASE/proj/srv" -log "$CASE/server.log" &
SRV_PID=$!
trap 'kill $SRV_PID 2>/dev/null' EXIT
waitfor_port $PORT || {
  echo "the demo server did not start"
  exit 1
}
echo "server up on 127.0.0.1:$PORT"

section "ce.lua: PreInstall returns the URL and the sha256 of the real file"
cat >ce.lua <<LUA
PLUGIN = {name = "ce", version = "0.0.1", description = "demo", author = "demo", minRuntimeVersion = "0.0.0"}
function PLUGIN:Available(ctx) return {{version = "1.0.0"}} end
function PLUGIN:PreInstall(ctx) return {version = "1.0.0", url = "$BASE/sdk.tar.gz", sha256 = "$(sha256_of srv/sdk.tar.gz)"} end
function PLUGIN:EnvKeys(ctx) return {} end
LUA
showc vfox add --source ./ce.lua
showc vfox install -y ce@1.0.0

section "the same URL with curl: without --compressed the bytes are the file, with it they are decoded"
rawget "$BASE/sdk.tar.gz" check.tar.gz && cmp check.tar.gz srv/sdk.tar.gz && echo "curl: identical"
rawget "$BASE/sdk.tar.gz" check2.tar.gz --compressed
echo "check2.tar.gz: $(kind check2.tar.gz)"
echo "$(size srv/sdk.tar.gz) srv/sdk.tar.gz"
echo "$(size check2.tar.gz) check2.tar.gz"

section "control: the same file served without the header (the /plain/ route), same checksum"
sed -e 's/name = "ce"/name = "ctl"/' -e "s|$BASE/sdk.tar.gz|$BASE/plain/sdk.tar.gz|" ce.lua >ctl.lua
showc vfox add --source ./ctl.lua
showc vfox install -y ctl@1.0.0

section "ce2.lua: no checksum, and http.download_file in Available"
cat >ce2.lua <<'LUA'
PLUGIN = {name = "ce2", version = "0.0.1", description = "demo", author = "demo", minRuntimeVersion = "0.0.0"}
local http = require("http")
function PLUGIN:Available(ctx)
  local err = http.download_file({url = "http://127.0.0.1:18081/sdk.tar.gz"}, os.getenv("OUT"))
  return {{version = "1.0.0"}}
end
function PLUGIN:PreInstall(ctx) return {version = "1.0.0", url = "http://127.0.0.1:18081/sdk.tar.gz"} end
function PLUGIN:EnvKeys(ctx) return {} end
LUA
showc vfox add --source ./ce2.lua
showc vfox install -y ce2@1.0.0
echo '$ OUT=$PWD/dl.bin vfox search ce2 --no-cache'
OUT=$PWD/dl.bin vfox search ce2 --no-cache >"$CASE/out.txt" 2>&1
echo "[exit $?]"
clean <"$CASE/out.txt"
echo "dl.bin: $(kind dl.bin)"
echo "$(size dl.bin) dl.bin"

section "what the server saw from vfox (method, path, client, Accept-Encoding)"
grep 'client=vfox' "$CASE/server.log"
