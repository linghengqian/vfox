#!/usr/bin/env bash
# probe for version-fox/vfox#1024: vfox install loads the whole archive into memory to check its checksum
# platforms: linux macos
# Peak memory is read with getrusage(2) through `srv rss` (srv.go, next to this file), so Windows is left out.
# PROBE_SRV is the executable built from srv.go. PROBE_NUMBERS=1 also prints the raw KiB figures (they vary a little).
# In the summary, "yes" is the bug. A vfox whose Verify streams the file prints "no" on every line of it.
. "${PROBE_LIB:?run this through probe/run-probes.sh}"

SRV=${PROBE_SRV:?the runner builds srv.go}
RIGHT=438a99b3914cba0202c3661abee01b58ed58b7384ac1dea7d573b9a36ddb6b6d # sha256 of 90 MiB of zero bytes
WRONG=0000000000000000000000000000000000000000000000000000000000000000

ESC=$(printf '\033')

# show_plain CMD...: like show, without the colour codes that vfox prints even when it is not on a terminal.
show_plain() {
  echo "\$ $*"
  "$@" 2>&1 | sed -e "s/$ESC\[[0-9;]*m//g"
  local rc=${PIPESTATUS[0]}
  echo "[exit $rc]"
}

# run_install SPEC FILE: `FILE=<file> /usr/bin/time -f %M vfox install -y <spec>` of the issue, with the peak
# resident set read by `srv rss` (GNU time is not on macOS or in a minimal Linux container). The download bar is left out.
run_install() {
  echo "\$ FILE=$2 vfox install -y $1"
  FILE=$2 "$SRV" rss -o "$CASE/rss" -- vfox install -y "$1" >"$CASE/out" 2>"$CASE/err"
  rc=$?
  sed -e "s/$ESC\[[0-9;]*m//g" -e "s|file: .*|file: <download directory>/$2|" "$CASE/out"
  tr '\r' '\n' <"$CASE/err" | grep -v -e '^Downloading' -e '^ *$'
  echo "[exit $rc]"
  PEAK=$(cat "$CASE/rss" 2>/dev/null)
  PEAK=${PEAK:--1}
  if [ -n "${PROBE_NUMBERS:-}" ]; then echo "(peak RSS $PEAK KiB)"; fi
  vfox uninstall "$1" >/dev/null 2>&1
}

# yesno A B: yes when A is larger than B
yesno() { if [ "$1" -gt "$2" ]; then echo yes; else echo no; fi; }

newcase chk

section "vfox"
show vfox --version

section "setup: two files of zero bytes, a file server on 127.0.0.1:18091, the plugin of the issue"
for mb in 10 90; do head -c $((mb * 1048576)) /dev/zero >big$mb.bin; done
"$SRV" serve -addr 127.0.0.1:18091 -dir . -ttl 120s &
SRV_PID=$!
trap 'kill $SRV_PID 2>/dev/null' EXIT
waitfor_port 18091 || {
  echo "the file server did not start"
  exit 1
}

cat >chk.lua <<'LUA'
PLUGIN = {name = "chk", version = "0.0.1", description = "demo", author = "demo", minRuntimeVersion = "0.0.0"}
function PLUGIN:Available(ctx) return {{version = "1.0.0"}} end
function PLUGIN:PreInstall(ctx) return {version = "1.0.0", url = "http://127.0.0.1:18091/" .. os.getenv("FILE")} end
function PLUGIN:EnvKeys(ctx) return {} end
LUA
show_plain vfox add --source ./chk.lua

section "no checksum, 10 MiB archive"
run_install chk@1.0.0 big10.bin
P10=$PEAK

section "no checksum, 90 MiB archive"
run_install chk@1.0.0 big90.bin
P90=$PEAK

# The same plugin, with the checksum read from the environment (the second paragraph of "Actual output").
cat >chksum.lua <<'LUA'
PLUGIN = {name = "chksum", version = "0.0.1", description = "demo", author = "demo", minRuntimeVersion = "0.0.0"}
function PLUGIN:Available(ctx) return {{version = "1.0.0"}} end
function PLUGIN:PreInstall(ctx) return {version = "1.0.0", url = "http://127.0.0.1:18091/" .. os.getenv("FILE"), sha256 = os.getenv("SUM")} end
function PLUGIN:EnvKeys(ctx) return {} end
LUA
section "the plugin with sha256 = os.getenv(\"SUM\")"
show_plain vfox add --source ./chksum.lua

section "right sha256, 90 MiB archive"
export SUM=$RIGHT
run_install chksum@1.0.0 big90.bin
PR=$PEAK

section "wrong sha256, 90 MiB archive"
export SUM=$WRONG
run_install chksum@1.0.0 big90.bin
PW=$PEAK
unset SUM

section "summary (peak resident set of the vfox process)"
if [ "$P10" -lt 0 ] || [ "$P90" -lt 0 ] || [ "$PR" -lt 0 ] || [ "$PW" -lt 0 ]; then
  echo "this system does not report the peak resident set of a child process"
  exit 0
fi
BIG=$((90 * 1024)) # KiB
echo "no checksum, 90 MiB: peak is larger than the archive: $(yesno "$P90" "$BIG")"
echo "no checksum: peak grows by more than 60 MiB from the 10 MiB to the 90 MiB archive: $(yesno $((P90 - P10)) $((60 * 1024)))"
echo "right sha256, 90 MiB: peak is larger than the archive: $(yesno "$PR" "$BIG")"
echo "wrong sha256, 90 MiB: peak is larger than the archive: $(yesno "$PW" "$BIG")"
