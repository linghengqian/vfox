# Helpers for probe scripts. A probe is a bash script that reproduces ONE issue and prints a transcript;
# the same script runs in the Linux container (box.sh), on GitHub's ubuntu, macOS and Windows runners (Git Bash).
#
#   . "${PROBE_LIB:?run this through probe/run-probes.sh}"
#
# Rules that keep a probe portable (bash 3.2 on macOS, Git Bash on Windows, GNU on Linux):
#   * only POSIX utilities and POSIX options; no `sed -i`, `readlink -f`, `date -d`, `stat -c`, `find -printf`,
#     `grep -P`, `mapfile`, `${var,,}`, associative arrays, `&>>`, `|&`;
#   * `vfox` (vfox.exe on Windows) is on PATH when the probe starts; the probe never needs root or the network
#     (127.0.0.1 only: PROBE_SRV is a static file server built by the runner, see below);
#   * everything the probe writes goes below $PROBE_TMP (newcase makes it).
# Like lib.sh this does not `set -e`: a failing vfox command is usually the thing under test.
set -u

case "$(uname -s)" in
  Linux*) PROBE_OS=linux ;;
  Darwin*) PROBE_OS=macos ;;
  MINGW* | MSYS* | CYGWIN*) PROBE_OS=windows ;;
  *) PROBE_OS=other ;;
esac
export PROBE_OS

# The directory of the vfox binary, found before newcase changes PATH.
if command -v vfox >/dev/null 2>&1; then
  PROBE_VFOX_DIR=$(dirname "$(command -v vfox)")
elif [ -x /opt/bin/vfox ]; then
  PROBE_VFOX_DIR=/opt/bin
else
  echo "probe-lib: no vfox on PATH" >&2
  PROBE_VFOX_DIR=
fi

# newcase NAME: a fresh HOME and project directory below $PROBE_TMP, vfox on PATH, cwd = project.
newcase() {
  if [ -z "${PROBE_TMP:-}" ]; then
    PROBE_TMP=$(mktemp -d 2>/dev/null || mktemp -d -t vfoxprobe)
    export PROBE_TMP
  fi
  CASE=$PROBE_TMP/$1
  rm -rf "$CASE"
  mkdir -p "$CASE/home" "$CASE/proj"
  export HOME=$CASE/home
  if [ "$PROBE_OS" = windows ]; then
    USERPROFILE=$(cygpath -w "$HOME")
    export USERPROFILE
  fi
  unset VFOX_HOME VFOX_CACHE VFOX_CONFIG VFOX_PLUGIN_DIR __VFOX_PID __VFOX_SHELL __VFOX_CURTMPPATH __VFOX_ORIG_PATH __VFOX_EXEC_VERSIONS
  case ":$PATH:" in
    *":$PROBE_VFOX_DIR:"*) ;;
    *) PATH=$PROBE_VFOX_DIR:$PATH ;;
  esac
  export PATH
  cd "$CASE/proj" || exit 1
}

# activate: what a user's ~/.bashrc does. Run once per simulated shell session.
activate() { eval "$(vfox activate bash)"; }

# prompt: what bash does before the next prompt (runs _vfox_hook, which evals `vfox env -s bash`).
# A script has no prompts, so call this after `vfox use` or `cd`.
prompt() { _vfox_hook; }

# section TITLE: a heading in the transcript.
section() { printf '\n=== %s\n' "$*"; }

# show CMD...: print the command, run it, print its exit status.
show() {
  echo "\$ $*"
  "$@"
  local rc=$?
  echo "[exit $rc]"
  return 0
}

# fakeplugin NAME [VERSION...]: write $CASE/NAME.lua, a one-file SDK plugin whose installs are fake.
# PostInstall drops bin/NAMEtool (a shell script; NAMEtool.cmd on Windows) that prints NAME and the version.
# `vfox add --source "$CASE/NAME.lua"` adds it. Versions default to 1.0.0 1.1.0 2.0.0.
fakeplugin() {
  local name=$1
  shift
  if [ $# -eq 0 ]; then set -- 1.0.0 1.1.0 2.0.0; fi
  local versions="" v
  for v in "$@"; do versions="$versions{version=\"$v\"},"; done
  local tpl
  tpl=$(
    cat <<'LUA'
PLUGIN = {name="@NAME@", version="0.0.1", description="fake @NAME@", author="probe", minRuntimeVersion="0.0.0"}
local function mkdirp(p)
  if RUNTIME.osType == "windows" then
    os.execute('mkdir "' .. p:gsub("/", "\\") .. '" >nul 2>&1')
  else
    os.execute("mkdir -p '" .. p .. "'")
  end
end
function PLUGIN:Available(ctx) return {@VERSIONS@} end
function PLUGIN:PreInstall(ctx) return {version=ctx.version} end
function PLUGIN:PostInstall(ctx)
  local info = ctx.sdkInfo["@NAME@"]
  local bin = info.path .. "/bin"
  mkdirp(bin)
  if RUNTIME.osType == "windows" then
    local f = assert(io.open(bin .. "/@NAME@tool.cmd", "wb"))
    f:write("@echo off\r\necho @NAME@tool " .. info.version .. "\r\n")
    f:close()
  else
    local f = assert(io.open(bin .. "/@NAME@tool", "w"))
    f:write("#!/bin/sh\necho @NAME@tool " .. info.version .. "\n")
    f:close()
    os.execute("chmod +x '" .. bin .. "/@NAME@tool'")
  end
end
function PLUGIN:EnvKeys(ctx) return {{key="PATH", value=ctx.path .. "/bin"}} end
LUA
  )
  tpl=${tpl//@NAME@/$name}
  tpl=${tpl//@VERSIONS@/$versions}
  printf '%s\n' "$tpl" >"$CASE/$name.lua"
}

# waitfor_port PORT: wait up to ~10 s until something listens on 127.0.0.1:PORT (bash's /dev/tcp).
waitfor_port() {
  local i=0
  while [ "$i" -lt 50 ]; do
    if (exec 3<>"/dev/tcp/127.0.0.1/$1") 2>/dev/null; then return 0; fi
    sleep 0.2 2>/dev/null || sleep 1
    i=$((i + 1))
  done
  return 1
}

# A probe that needs an HTTP server ships its own single-file Go program (stdlib only) next to probe.sh as
# srv.go. The runner builds it and sets PROBE_SRV to the executable; start it from the probe, for example
#   "$PROBE_SRV" -addr 127.0.0.1:18080 -dir "$CASE/www" &
# The flags are those of the program the probe's author wrote; the runner passes nothing.
