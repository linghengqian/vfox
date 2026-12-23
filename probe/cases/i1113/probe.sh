#!/usr/bin/env bash
# probe for version-fox/vfox#1113: vfox add and vfox update ignore the sha256 that the registry manifest records for a plugin zip
. "${PROBE_LIB:?run this through probe/run-probes.sh}"

# srv.go (next to this file) is the helper: `srv -addr A -dir D` is the static file server, `srv -zip OUT -in FILE` writes
# a zip with FILE as main.lua (stored, fixed time), because `zip` is not installed everywhere. The runner builds it.
SRV=${PROBE_SRV:?the runner builds srv.go}
PORT=18113
BASE=http://127.0.0.1:$PORT
ZERO=0000000000000000000000000000000000000000000000000000000000000000

newcase base
SRC=$PROBE_TMP/src
WWW=$PROBE_TMP/reg
ZIPS=$PROBE_TMP/zips
mkdir -p "$SRC" "$WWW" "$ZIPS"

# The three demo plugins of the issue, each one file, main.lua of a zip.
cat >"$SRC/alpha.lua" <<'LUA'
PLUGIN = {name = "alpha", version = "0.0.1", description = "alpha as the registry recorded it", author = "demo", minRuntimeVersion = "0.0.0"}
function PLUGIN:Available(ctx) return {{version = "1.0.0"}} end
function PLUGIN:PreInstall(ctx) return {version = ctx.version} end
function PLUGIN:EnvKeys(ctx) return {{key = "PATH", value = ctx.path .. "/bin"}} end
LUA
cat >"$SRC/alpha-other.lua" <<'LUA'
PLUGIN = {name = "alpha", version = "0.0.1", description = "alpha as served by someone else", author = "demo", minRuntimeVersion = "0.0.0"}
function PLUGIN:Available(ctx) return {{version = "1.0.0"}} end
function PLUGIN:PreInstall(ctx) return {version = ctx.version} end
function PLUGIN:EnvKeys(ctx) return {{key = "PATH", value = ctx.path .. "/bin"}} end
LUA
cat >"$SRC/alpha-v2.lua" <<'LUA'
PLUGIN = {name = "alpha", version = "0.0.2", description = "alpha 0.0.2 as served by someone else", author = "demo", minRuntimeVersion = "0.0.0"}
function PLUGIN:Available(ctx) return {{version = "1.0.0"}} end
function PLUGIN:PreInstall(ctx) return {version = ctx.version} end
function PLUGIN:EnvKeys(ctx) return {{key = "PATH", value = ctx.path .. "/bin"}} end
LUA
for n in alpha alpha-other alpha-v2; do "$SRV" -zip "$ZIPS/$n.zip" -in "$SRC/$n.lua"; done

sha() {
  if command -v sha256sum >/dev/null 2>&1; then
    sha256sum "$1" | cut -d' ' -f1
  else
    shasum -a 256 "$1" | cut -d' ' -f1
  fi
}
H_ALPHA=$(sha "$ZIPS/alpha.zip")
H_OTHER=$(sha "$ZIPS/alpha-other.zip")
H_V2=$(sha "$ZIPS/alpha-v2.zip")

ESC=$(printf '\033')
# clean: no colours, no carriage returns, no trailing blanks, no random download directory, and the three
# digests under their names (the bytes of a zip depend on the Go version that wrote it).
clean() {
  tr -d '\r' | sed \
    -e "s/${ESC}\[[0-9;?]*[A-Za-z]//g" \
    -e 's/vfox-dl-[0-9][0-9]*/vfox-dl-N/g' \
    -e 's/[ ]*$//' \
    -e "s/$H_ALPHA/<sha256 of alpha.zip>/g" \
    -e "s/$H_OTHER/<sha256 of alpha-other.zip>/g" \
    -e "s/$H_V2/<sha256 of alpha-v2.zip>/g"
}
# showc CMD...: like show, but the output goes through clean.
showc() {
  echo "\$ $*"
  "$@" >"$PROBE_TMP/out.txt" 2>&1
  local rc=$?
  clean <"$PROBE_TMP/out.txt"
  echo "[exit $rc]"
}
# manifest VERSION URL HASH: write the registry manifest alpha.json.
manifest() {
  printf '{"name":"alpha","version":"%s","license":"Apache 2.0","minRuntimeVersion":"0.0.0","downloadUrl":"%s","sha256":"%s"}\n' \
    "$1" "$2" "$3" >"$WWW/alpha.json"
  echo "alpha.json: $(clean <"$WWW/alpha.json")"
}
# serve FILE [PATH]: the file the server hands out for PATH (default /alpha.zip).
serve() {
  local dest=${2:-alpha.zip}
  mkdir -p "$(dirname "$WWW/$dest")"
  cp "$ZIPS/$1" "$WWW/$dest"
  echo "the server serves $1 as /$dest"
}

"$SRV" -addr 127.0.0.1:$PORT -dir "$WWW" 2>/dev/null &
SRV_PID=$!
trap 'kill $SRV_PID 2>/dev/null' EXIT
waitfor_port $PORT || {
  echo "the server did not start"
  exit 1
}

section "1. the manifest hash matches the zip that is served (what a check would accept)"
newcase c1
manifest 0.0.1 $BASE/alpha.zip "$H_ALPHA"
serve alpha.zip
showc vfox config registry.address $BASE
showc vfox add alpha

section "2. alpha.zip on the server is replaced by alpha-other.zip; the manifest still has the old hash"
newcase c2
manifest 0.0.1 $BASE/alpha.zip "$H_ALPHA"
serve alpha-other.zip
showc vfox config registry.address $BASE
showc vfox add alpha

section "3. the manifest hash is 64 zeros, which no file has; the server serves alpha-other.zip"
newcase c3
manifest 0.0.1 $BASE/alpha.zip "$ZERO"
serve alpha-other.zip
showc vfox config registry.address $BASE
showc vfox add alpha

section "4. vfox update: 0.0.1 is installed from the original zip; the registry now offers 0.0.2 with the 64 zeros, and serves alpha-v2.zip"
newcase c4
manifest 0.0.1 $BASE/alpha.zip "$H_ALPHA"
serve alpha.zip
showc vfox config registry.address $BASE
showc vfox add alpha
manifest 0.0.2 $BASE/alpha.zip "$ZERO"
serve alpha-v2.zip
showc vfox update alpha
echo "installed main.lua: $(sed -n 1p "$HOME/.vfox/plugin/alpha/main.lua" | cut -c1-92)"

section "5. github.baseUrl names a mirror; the manifest has a github.com downloadUrl with the real hash, and the mirror serves alpha-other.zip under that path"
newcase c5
manifest 0.0.1 https://github.com/example/alpha/releases/download/v0.0.1/alpha.zip "$H_ALPHA"
serve alpha-other.zip example/alpha/releases/download/v0.0.1/alpha.zip
showc vfox config registry.address $BASE
showc vfox config github.baseUrl $BASE
showc vfox add alpha

# Not one of the five cases of the issue text: a third way to the same zip. The plugin is not added, so
# `vfox install` adds it from the registry by itself (LookupSdkWithInstall), and that path hands Add a bare URL.
section "6. (extra) the plugin is not added yet and vfox install adds it by itself: manifest hash as in case 2, the server serves alpha-other.zip"
newcase c6
manifest 0.0.1 $BASE/alpha.zip "$H_ALPHA"
serve alpha-other.zip
showc vfox config registry.address $BASE
showc vfox install -y alpha@1.0.0
