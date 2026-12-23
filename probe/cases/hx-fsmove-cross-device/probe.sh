#!/usr/bin/env bash
# probe for version-fox/vfox#1023: Lua fs.move when the source is on another file system (Linux: /dev/shm,
# macOS: a mounted disk image, Windows: the D: drive of the runner against the C: drive of the home)
. "${PROBE_LIB:?run this through probe/run-probes.sh}"
newcase hx
STAGE=""
case "$PROBE_OS" in
  linux)
    if [ -d /dev/shm ] && [ -w /dev/shm ]; then STAGE=/dev/shm/probe-stage-$$; fi
    ;;
  macos)
    if hdiutil create -size 20m -fs HFS+ -volname probevol -ov "$PROBE_TMP/p.dmg" >/dev/null 2>&1 &&
      mkdir -p "$PROBE_TMP/vol" &&
      hdiutil attach "$PROBE_TMP/p.dmg" -mountpoint "$PROBE_TMP/vol" -nobrowse >/dev/null 2>&1; then
      STAGE=$PROBE_TMP/vol/stage
    fi
    ;;
  windows)
    if [ -n "${RUNNER_TEMP:-}" ]; then STAGE=$(cygpath -u "$RUNNER_TEMP")/probe-stage; fi
    ;;
esac
if [ -z "$STAGE" ]; then
  echo "no second file system available here"
  exit 0
fi
mkdir -p "$STAGE/dir"
echo hello >"$STAGE/file.txt"
echo nested >"$STAGE/dir/n.txt"
if [ "$PROBE_OS" = windows ]; then STAGE_DIR=$(cygpath -w "$STAGE"); else STAGE_DIR=$STAGE; fi
export STAGE_DIR
section "devices: stage and home"
case "$PROBE_OS" in
  linux) stat -c 'stage dev=%d' "$STAGE"; stat -c 'home  dev=%d' "$HOME" ;;
  macos) stat -f 'stage dev=%d' "$STAGE"; stat -f 'home  dev=%d' "$HOME" ;;
  windows) echo "stage: $STAGE_DIR"; echo "home:  $(cygpath -w "$HOME")" ;;
esac
cat >"$CASE/fsmove.lua" <<'LUA'
PLUGIN = {name = "fsmove", version = "0.0.1", description = "x", author = "x", minRuntimeVersion = "0.0.0"}
function PLUGIN:Available(ctx) return {{version = "1.0.0"}} end
function PLUGIN:PreInstall(ctx) return {version = ctx.version} end
function PLUGIN:EnvKeys(ctx) return {} end
function PLUGIN:PostInstall(ctx)
  local fs = require("fs")
  local stage = os.getenv("STAGE_DIR")
  print("fs.move file:", pcall(fs.move, stage .. "/file.txt", ctx.rootPath .. "/file.txt"))
  print("fs.move dir: ", pcall(fs.move, stage .. "/dir", ctx.rootPath .. "/dir"))
  print("fs.copy file:", pcall(fs.copy, stage .. "/file.txt", ctx.rootPath .. "/copy.txt"))
end
LUA
section "install"
show vfox add --source "$CASE/fsmove.lua"
show vfox install -y fsmove@1.0.0
section "what ended up in the version directory"
ls -A "$HOME/.vfox/cache/fsmove/v-1.0.0"
rm -rf "$STAGE"
if [ "$PROBE_OS" = macos ]; then hdiutil detach "$PROBE_TMP/vol" >/dev/null 2>&1 || true; fi
