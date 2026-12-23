#!/usr/bin/env bash
# probe for version-fox/vfox#1019: a damaged .7z crashes vfox install with a Go panic or a fatal out of memory error
. "${PROBE_LIB:?run this through probe/run-probes.sh}"

# Differences from the issue text: the two archives are decoded with base64 -d or -D (older macOS), the static
# server of the probe replaces python3 -m http.server, every case gets its own HOME, and the output is
# normalised (colours, the progress bar, random directory numbers, addresses of the stack trace).
# Case 3 is not in the issue: a valid archive whose header says it has 4,000,000,000 folders.

b64d() { base64 -d 2>/dev/null || base64 -D; }
ESC=$(printf '\033')
PORT=18080
URL=http://127.0.0.1:$PORT

newcase prepare
WWW=$PROBE_TMP/www
mkdir -p "$WWW"

# a valid 227-byte 7z archive with three header bytes set to 0xFF (panic)
echo 'N3q8ryccAAQMd/NDoQAAAAAAAAAiAAAAAAAAACXEUJ4BAA0jIS9iaW4vc2gKbGliCgAAAIEzB64PzxYxDAfIQ39Bsfr931/lO9ZICPvBaeTI1BgyxmngAFIZj0JpAwKw2YZoElOIlqAIRgIWd7JUxfGpEwPaeun3BX7pG05Fd8UCwyjHqkmICfwfMc42sR30a9AsPT3NmFFL/eDfVvoVLvC87oJZ+6HjKEyQK611Ai1OWIcyzTDLv3M43KtaTAAAABcGEgEJgI8ABwsBAAEjA////10AEAAADID6CgFSuRukAAA=' | b64d > "$WWW/broken-panic.7z"
# a 302-byte one whose header asks for a 103 GB buffer (fatal error: out of memory)
echo 'N3q8ryccAAS+kZk+vQAAAAAAAAAiAAAAAAAAAPMuqLYBABsvdG1wcmVhbApyZWFsLi4vb3V0c2lkZS4uLy4uAAAAgTMHrg/QDrA8nz9HQQuzhjUvF/0mG4dVtnRnt+wWp+HRdF/zqd8+sJnq10SNqViqadLCHsnsdCDC27BddA6XpC8T6nlbgf2cuvksqTZZOwbUzYu7rZXDvZJ9bK7pMX/XBQI1teUgtrBaYY0kJrSMLwlADUg9XjZ3lEyAC9w0PmznXqzU7wDPQCloYjN1HdfqJuy2k5leSGVgAAAXBiABCYCdAAcLAQDzLqi2AQAbL3RtcHJlYWwKcmVhbC4uL291dHNpZGUuLi8uLgAAAIEzB64P0A6wPAEjAwEBBV0AEAAADID2CgHGECC4AAA=' | b64d > "$WWW/broken-oom.7z"
# extra case: the same archive, repaired, with the folder count of its header set to 4,000,000,000 (both CRCs are valid)
echo 'N3q8ryccAAR7cwXkoQAAAAAAAAAmAAAAAAAAAMcztbsBAA0jIS9iaW4vc2gKbGliCgAAAIEzB64PzxYxDAfIQ39Bsfr931/lO9ZICPvBaeTI1BgyxmngAFIZj0JpAwKw2YZoElOIlqAIRgIWd7JUxfGpEwPaeun3BX7pG05Fd8UCwyjHqkmICfwfMc42sR30a9AsPT3NmFFL/eDfVvoVLvC87oJZ+6HjKEyQK611Ai1OWIcyzTDLv3M43KtaTAAAABcGEgEJgI8ABwvwAChr7gABIwMBAQVdABAAAAyA+goBUrkbpAAA' | b64d > "$WWW/broken-folders.7z"
# control: damaged archives of other formats
mkdir -p "$PROBE_TMP/ctl/bin"
printf '#!/bin/sh\necho hi\n' > "$PROBE_TMP/ctl/bin/tool"
(cd "$PROBE_TMP/ctl" && tar -czf whole.tar.gz bin && head -c 60 whole.tar.gz > "$WWW/truncated.tar.gz")
printf 'this is not a zip file\n' > "$WWW/not-a-zip.zip"

section "the archives"
for f in broken-panic.7z broken-oom.7z broken-folders.7z truncated.tar.gz not-a-zip.zip; do
  printf '%s: %s bytes\n' "$f" "$(wc -c < "$WWW/$f" | tr -d ' ')"
done

# python3 -m http.server 18080 --bind 127.0.0.1 &   (serves the archives)
"${PROBE_SRV:?the runner builds srv.go}" -addr 127.0.0.1:$PORT -dir "$WWW" &
SRV_PID=$!
waitfor_port $PORT || echo "the file server did not start"

write_plugin() {
  cat > sz.lua <<'LUA'
PLUGIN = {name = "sz", version = "0.0.1", description = "demo", author = "demo", minRuntimeVersion = "0.0.0"}
function PLUGIN:Available(ctx) return {{version = "1.0.0"}} end
function PLUGIN:PreInstall(ctx) return {version = "1.0.0", url = os.getenv("ARC_URL")} end
function PLUGIN:EnvKeys(ctx) return {} end
LUA
}

# install_case FILE: a fresh HOME, vfox add --source ./sz.lua, then vfox install -y sz@1.0.0 with ARC_URL set.
install_case() {
  newcase "case-$1"
  write_plugin
  vfox add --source ./sz.lua > "$CASE/add.txt" 2>&1
  section "vfox install of $1"
  echo "\$ ARC_URL=$URL/$1 vfox install -y sz@1.0.0"
  ARC_URL=$URL/$1 vfox install -y sz@1.0.0 > "$CASE/out.txt" 2> "$CASE/err.txt"
  echo "exit code: $?"
  echo "--- stdout"
  tr -d '\r' < "$CASE/out.txt" | sed -e "s/${ESC}\[[0-9;]*m//g" -e 's|^Unpacking .*\.download-[0-9]*[/\\]|Unpacking <cache>/sz/.download-N/|'
  echo "--- stderr (progress bar dropped; first panic or fatal line; the sevenzip and vfox frames)"
  tr -d '\r' < "$CASE/err.txt" | sed -e "s/${ESC}\[[0-9;]*m//g" > "$CASE/err-plain.txt"
  grep -v '^Downloading' "$CASE/err-plain.txt" | grep -E '^(panic:|fatal error:|failed|Error)' | head -3
  grep -E '^github.com/(bodgit/sevenzip|version-fox/vfox)' "$CASE/err-plain.txt" | sed 's/([^()]*)$//' | head -9
  echo "--- left in the cache of the plugin (locks are meant to stay)"
  LC_ALL=C ls -A "$HOME/.vfox/cache/sz" 2>/dev/null | sed 's/\.download-[0-9]*/.download-N/'
}

install_case broken-panic.7z
install_case broken-oom.7z
install_case broken-folders.7z
section "the same for damaged archives of other formats (they fail with exit code 1)"
install_case truncated.tar.gz
install_case not-a-zip.zip

kill "$SRV_PID" 2>/dev/null
wait "$SRV_PID" 2>/dev/null
exit 0
