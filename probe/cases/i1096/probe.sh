#!/usr/bin/env bash
# probe for version-fox/vfox#1096: `vfox uninstall` cannot remove an interrupted installation
. "${PROBE_LIB:?run this through probe/run-probes.sh}"
newcase interrupted

# The plugin of the issue, with two portability changes: PostInstall waits in Lua instead of
# running `sleep` (so no child process outlives the killed vfox, and it needs no `sleep` on
# Windows), and it makes bin/ with the helper of probe-lib's fakeplugin (`mkdir -p '...'` does
# not work in cmd.exe).
cat >alpha.lua <<'LUA'
PLUGIN = {name = "alpha", version = "0.0.1", description = "demo", author = "demo", minRuntimeVersion = "0.0.0"}
local function mkdirp(p)
    if RUNTIME.osType == "windows" then
        os.execute('mkdir "' .. p:gsub("/", "\\") .. '" >nul 2>&1')
    else
        os.execute("mkdir -p '" .. p .. "'")
    end
end
function PLUGIN:Available(ctx) return {{version = "1.1.0"}, {version = "1.0.0"}} end
function PLUGIN:PreInstall(ctx) return {version = ctx.version} end
function PLUGIN:PostInstall(ctx)
    local stop = os.time() + tonumber(os.getenv("ALPHA_SLEEP") or "0") -- stands for a long build step
    while os.time() < stop do end
    mkdirp(ctx.sdkInfo["alpha"].path .. "/bin")
end
function PLUGIN:EnvKeys(ctx) return {{key = "PATH", value = ctx.path .. "/bin"}} end
LUA

ALPHA_DIR=$HOME/.vfox/cache/alpha

# lsdir: `ls -A ~/.vfox/cache/alpha`, in the C locale, and without the path in the error.
lsdir() {
  echo '$ ls -A ~/.vfox/cache/alpha'
  if [ -d "$ALPHA_DIR" ]; then
    LC_ALL=C ls -A "$ALPHA_DIR" | sed 's/^/  /'
  else
    echo "  (the directory does not exist)"
  fi
}

# interrupted_install VERSION: `ALPHA_SLEEP=20 vfox install -y alpha@VERSION` in the background; once its
# marker exists and two more seconds have passed (it is waiting in PostInstall) it is killed with SIGKILL,
# which is what a crash does. Ctrl-C (SIGINT) leaves the same files; a plain `kill -INT` of a background
# job does nothing in a script unless job control is on (`set -m`), so SIGKILL is the portable choice.
interrupted_install() {
  echo "\$ ALPHA_SLEEP=20 vfox install -y alpha@$1     (killed with SIGKILL two seconds in)"
  (
    ALPHA_SLEEP=20 vfox install -y "alpha@$1" >"$CASE/install.out" 2>&1 &
    pid=$!
    n=0
    while [ ! -e "$ALPHA_DIR/.v-$1.installing" ] && [ "$n" -lt 100 ]; do
      sleep 0.1 2>/dev/null || sleep 1
      n=$((n + 1))
    done
    sleep 2
    kill -9 "$pid"
    wait "$pid"
    echo $? >"$CASE/install.status"
  ) 2>/dev/null
  cat "$CASE/install.out"
  echo "[exit $(cat "$CASE/install.status")]"
}

# The commands of "To reproduce".
show vfox add --source ./alpha.lua
activate

section "a normal version, for comparison"
show vfox install -y alpha@1.0.0
show vfox uninstall alpha@1.0.0
lsdir

section "an installation that is interrupted two seconds into PostInstall"
interrupted_install 1.1.0
lsdir
if [ -e "$ALPHA_DIR/.v-1.1.0.installing" ]; then interrupted=yes; else interrupted=no; fi
show vfox list alpha
show vfox doctor
show vfox uninstall alpha@1.1.0
lsdir
if [ -e "$ALPHA_DIR/.v-1.1.0.installing" ] || [ -d "$ALPHA_DIR/v-1.1.0" ]; then left=yes; else left=no; fi

section "the fix that doctor offers works, and then the version can be removed"
show vfox install -y alpha@1.1.0
show vfox uninstall alpha@1.1.0
lsdir

section "result"
if [ "$interrupted" = no ]; then
  echo "inconclusive: the installation was not interrupted (no .installing marker after the kill)"
elif [ "$left" = yes ]; then
  echo "bug present: vfox uninstall alpha@1.1.0 removed nothing of the interrupted installation"
else
  echo "bug not present: vfox uninstall alpha@1.1.0 removed the interrupted installation"
fi
