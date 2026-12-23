#!/usr/bin/env bash
# probe for version-fox/vfox#1097: os.exit in a plugin hook ends vfox on the spot, while plugin run turns it into an error
. "${PROBE_LIB:?run this through probe/run-probes.sh}"
export LC_ALL=C
# One stream for stdout and stderr, so that the order of the lines is the order they were written in
# (docker run keeps the two apart, and vfox writes a failure to both).
exec 2>&1

# write_demo NAME UPPER: the demo plugin of the issue, NAME.lua in the current directory
# (alpha.lua is `write_demo alpha ALPHA`, beta.lua is `write_demo beta BETA`).
# Portability change: the os.execute that makes the bin directory goes through the same mkdir helper
# as fakeplugin in probe-lib, because on Windows vfox runs os.execute through cmd.exe, where
# `mkdir -p '...'` is not valid. On Linux and macOS the file is the text of the issue.
write_demo() {
  cat >"$1.lua" <<LUA
PLUGIN = {name = "$1", version = "0.0.1", description = "demo", author = "demo", minRuntimeVersion = "0.0.0"}
function PLUGIN:Available(ctx) return {{version = "2.0.0"}, {version = "1.1.0"}, {version = "1.0.0"}} end
function PLUGIN:PreInstall(ctx)
    if os.getenv("$2_EXIT") == "pre" then os.exit(3) end
    return {version = ctx.version}
end
function PLUGIN:PostInstall(ctx)
    if os.getenv("$2_EXIT") == "post" then os.exit(4) end
    local p = ctx.sdkInfo["$1"].path .. "/bin"
    if RUNTIME.osType == "windows" then
        os.execute('mkdir "' .. p:gsub("/", "\\\\") .. '" >nul 2>&1')
    else
        os.execute("mkdir -p '" .. p .. "'")
    end
end
function PLUGIN:EnvKeys(ctx) return {{key = "PATH", value = ctx.path .. "/bin"}} end
LUA
}

# showq CMD...: like show, for `install --all`, whose progress spinner writes carriage returns, control
# sequences, a changing glyph and the elapsed seconds. The filter keeps the text of each frame once, so
# that the transcript does not depend on timing. With NOPROGRESS=1 the progress lines are left out.
showq() {
  echo "\$ $*"
  "$@" >"$PROBE_TMP/out.txt" 2>&1
  local rc=$?
  local esc
  esc=$(printf '\033')
  tr '\r' '\n' <"$PROBE_TMP/out.txt" | sed "s/${esc}\[[0-9;]*[A-Za-z]//g" | LC_ALL=C tr -d '\200-\377' |
    sed 's/([0-9]*s)/(Ns)/; s/^ *\[/ [/' | grep -v '^$' | uniq | dropprogress
  echo "[exit $rc]"
  return 0
}
dropprogress() {
  if [ -n "${NOPROGRESS:-}" ]; then
    grep -v -F -e 'installing...' -e 'Installation completed'
  else
    cat
  fi
}

# lsdir: `ls -A` of the alpha cache directory, indented, with the home directory written as ~.
lsdir() {
  echo '$ ls -A ~/.vfox/cache/alpha'
  if [ -d "$HOME/.vfox/cache/alpha" ]; then
    ls -A "$HOME/.vfox/cache/alpha" | sed 's/^/  /'
  else
    echo "  (the directory does not exist)"
  fi
}

newcase osexit

section "setup: the two demo plugins, and dev/main.lua (a copy of alpha.lua) for plugin run"
write_demo alpha ALPHA
write_demo beta BETA
mkdir dev && cp alpha.lua dev/main.lua
show vfox add --source ./alpha.lua
show vfox add --source ./beta.lua
activate

section "os.exit(3) in PreInstall"
show env ALPHA_EXIT=pre vfox install -y alpha@1.0.0
lsdir

section "os.exit(4) in PostInstall"
show env ALPHA_EXIT=post vfox install -y alpha@1.1.0
lsdir
show vfox list alpha
show vfox doctor

section "two SDKs in one command: .vfox.toml names alpha and beta, alpha calls os.exit(3)"
printf '[tools]\nalpha = "2.0.0"\nbeta = "1.0.0"\n' >.vfox.toml
showq env ALPHA_EXIT=pre vfox install --all -y
show vfox list beta

section "the same hook under vfox plugin run, which turns os.exit into an error"
show env ALPHA_EXIT=pre vfox plugin run ./dev PreInstall --input '{"version":"1.0.0"}' --json --offline

# For comparison: the same plugin with error() in the places where it called os.exit, in a fresh HOME.
newcase osexit-error
write_demo alpha ALPHA
write_demo beta BETA
sed 's/os\.exit(3)/error("alpha is not available here")/; s/os\.exit(4)/error("alpha failed in PostInstall")/' alpha.lua >alpha-error.lua
vfox add --source ./alpha-error.lua >/dev/null 2>&1
vfox add --source ./beta.lua >/dev/null 2>&1
activate

section "for comparison: error() in PostInstall (what an ordinary failing hook leaves behind)"
show env ALPHA_EXIT=post vfox install -y alpha@1.1.0
lsdir
show vfox list alpha

section "for comparison: what a successful install leaves behind"
show vfox install -y alpha@1.0.0
lsdir

section "for comparison: the same .vfox.toml, error() in alpha's PreInstall, install --all goes on (progress lines left out)"
printf '[tools]\nalpha = "2.0.0"\nbeta = "1.0.0"\n' >.vfox.toml
NOPROGRESS=1 showq env ALPHA_EXIT=pre vfox install --all -y
show vfox list beta
