#!/usr/bin/env bash
# probe for version-fox/vfox#1026: install.sh asks for ..._linux_armv7l / ..._linux_i686 (no such release assets), leaves a junk file
#
# Runs install.sh (an exact copy of the file at 61aac246, kept at the end of this script; set PROBE_INSTALL_SH to
# the path of another copy to run that one instead) against a local stand-in for GitHub (srv.go) that has the five
# Linux assets of the v1.1.1 release and answers every other asset like github.com does: 404, body "Not Found".
# Differences from the commands in the issue, all because the probe has no network and runs on every OS:
#   * the release comes from 127.0.0.1 (--vfox-installer-github-base-url), not from github.com;
#   * `uname` is a wrapper for both -s (Linux, so that macOS and Windows ask for Linux assets) and -m (the case);
#   * --user, so that the cases that do install put the file below the test HOME and never use sudo;
#   * curl's progress meter and blank lines are removed from the transcript, because their numbers change per run;
#   * a system without curl (the Linux test container) gets a small bash stand-in named curl, which does what
#     curl does for the three kinds of call that install.sh makes (see write_curl_shim).
. "${PROBE_LIB:?run this through probe/run-probes.sh}"
newcase install-arch
unset GITHUB_TOKEN

# leftovers: list what is in the current directory
leftovers() {
  local f n=0
  for f in ./* ./.[!.]*; do
    [ -e "$f" ] || continue
    n=$((n + 1))
    if [ -f "$f" ]; then
      printf '  %s: %s bytes: %s\n' "${f#./}" "$(wc -c <"$f" | tr -d ' ')" "$(head -c 40 "$f")"
    else
      printf '  %s/ (directory)\n' "${f#./}"
    fi
  done
  if [ "$n" -eq 0 ]; then echo "  (nothing)"; fi
}

# write_uname_mock FILE REAL_UNAME: uname that says Linux for -s and $FAKE_ARCH for -m
write_uname_mock() {
  {
    printf '#!/bin/sh\n'
    printf 'case "$1" in\n'
    printf '  -s) echo Linux ;;\n'
    printf '  -m) echo "$FAKE_ARCH" ;;\n'
    printf '  *) exec "%s" "$@" ;;\n' "$2"
    printf 'esac\n'
  } >"$1"
  chmod +x "$1"
}

# write_curl_shim FILE: a stand-in for curl, used only where there is no curl. It speaks HTTP/1.0 over bash's /dev/tcp
# and understands what install.sh passes: --silent URL, -LO URL, -fLO URL. Like curl, without -f the body of an HTTP error
# is the output (with -O it is saved under the last segment of the URL that was asked for, whatever redirects follow),
# and with -f a status of 400 or more gives exit status 22 and no output.
write_curl_shim() {
  cat >"$1" <<'SHIM'
#!/bin/bash
follow=0 save=0 fail=0 url=
while [ $# -gt 0 ]; do
  case "$1" in
    --header | -H) shift ;;
    --location) follow=1 ;;
    --fail) fail=1 ;;
    --*) ;;
    -?*)
      opts=${1#-}
      while [ -n "$opts" ]; do
        case "${opts%"${opts#?}"}" in
          L) follow=1 ;;
          O) save=1 ;;
          f) fail=1 ;;
        esac
        opts=${opts#?}
      done
      ;;
    *) url=$1 ;;
  esac
  shift
done
orig=$url
hops=0
while :; do
  hostport=${url#http://}
  hostport=${hostport%%/*}
  path=/${url#http://*/}
  host=${hostport%%:*}
  port=${hostport##*:}
  exec 3<>"/dev/tcp/$host/$port" || exit 7
  printf 'GET %s HTTP/1.0\r\nHost: %s\r\nConnection: close\r\n\r\n' "$path" "$hostport" >&3
  IFS= read -r line <&3
  status=${line#* }
  status=${status%% *}
  status=${status:-0}
  location=
  while IFS= read -r line <&3; do
    line=${line%$'\r'}
    [ -n "$line" ] || break
    case "$line" in
      [Ll]ocation:*) location=${line#*: } ;;
    esac
  done
  if [ "$follow" = 1 ] && [ "$status" -ge 300 ] && [ "$status" -lt 400 ] && [ -n "$location" ] && [ "$hops" -lt 10 ]; then
    exec 3<&-
    case "$location" in
      /*) url=http://$hostport$location ;;
      *) url=$location ;;
    esac
    hops=$((hops + 1))
    continue
  fi
  break
done
if [ "$fail" = 1 ] && [ "$status" -ge 400 ]; then
  echo "curl: (22) The requested URL returned error: $status" >&2
  exit 22
fi
if [ "$save" = 1 ]; then cat <&3 >"${orig##*/}"; else cat <&3; fi
SHIM
  chmod +x "$1"
}

# start_server: srv.go on a free port; sets SRV_PID and ADDR (127.0.0.1:PORT)
start_server() {
  local i=0
  rm -f "$CASE/srv.addr"
  "${PROBE_SRV:?the runner builds srv.go}" -portfile "$CASE/srv.addr" -ttl 100s >"$CASE/srv.log" 2>&1 &
  SRV_PID=$!
  while [ ! -s "$CASE/srv.addr" ] && [ "$i" -lt 50 ]; do
    sleep 0.2 2>/dev/null || sleep 1
    i=$((i + 1))
  done
  if [ ! -s "$CASE/srv.addr" ]; then
    echo "probe: the mock server did not start (PROBE_SRV=${PROBE_SRV:-unset})"
    cat "$CASE/srv.log"
    exit 1
  fi
  ADDR=$(cat "$CASE/srv.addr")
  PORT=${ADDR##*:}
}

# run_installer ARCH: what the issue's loop does for one value of `uname -m`, in a fresh empty directory
run_installer() {
  local arch=$1 rc out
  rm -rf "$CASE/cwd/$arch" "$HOME/.local"
  mkdir -p "$CASE/cwd/$arch"
  section "uname -m = $arch"
  echo '$ bash install.sh --user --vfox-installer-github-base-url=http://127.0.0.1:PORT'
  out=$CASE/out-$arch.txt
  (
    export FAKE_ARCH=$arch
    PATH=$CASE/mock:$HOME/.local/bin:$PATH
    export PATH
    cd "$CASE/cwd/$arch" || exit 99
    bash "$INSTALL_SH" --user "--vfox-installer-github-base-url=http://$ADDR"
  ) >"$out" 2>&1
  rc=$?
  tr '\r' '\n' <"$out" | sed -e "s|$HOME|~|g" -e "s|127\.0\.0\.1:$PORT|127.0.0.1:PORT|g" |
    grep -v -E '% Total|Dload|^ *[0-9]+ +[0-9.]+[kMGTP]? +[0-9]+ |^[[:space:]]*$'
  echo "[exit $rc]"
  echo "files left in the current directory:"
  (cd "$CASE/cwd/$arch" && leftovers)
  if [ -f "$HOME/.local/bin/vfox" ]; then
    echo "installed: $("$HOME/.local/bin/vfox")"
  else
    echo "installed: nothing"
  fi
}

run_probe() {
  local real_uname arch
  real_uname=$(command -v uname)
  INSTALL_SH=$CASE/install.sh
  if [ -n "${PROBE_INSTALL_SH:-}" ]; then
    cp "$PROBE_INSTALL_SH" "$INSTALL_SH"
  else
    write_install_sh "$INSTALL_SH"
  fi
  mkdir -p "$CASE/mock"
  write_uname_mock "$CASE/mock/uname" "$real_uname"
  if ! command -v curl >/dev/null 2>&1; then
    write_curl_shim "$CASE/mock/curl"
  fi
  start_server
  trap 'kill "$SRV_PID" 2>/dev/null' EXIT

  section "the release the mock serves (v1.1.1: the five Linux assets of the real release; any other name is a 404 with the body Not Found)"
  echo "vfox_1.1.1_linux_aarch64.tar.gz vfox_1.1.1_linux_armv7.tar.gz vfox_1.1.1_linux_i386.tar.gz"
  echo "vfox_1.1.1_linux_loong64.tar.gz vfox_1.1.1_linux_x86_64.tar.gz"

  for arch in x86_64 aarch64 i386 armv7l armv8l i686 armv6l riscv64; do
    run_installer "$arch"
  done
}

# An exact copy of install.sh at version-fox/vfox 61aac246 (main on 2026-12-21).
write_install_sh() {
  cat >"$1" <<'VFOX_INSTALL_SH'
#!/bin/bash
# Copyright 2026 Han Li and contributors
#
# Licensed under the Apache License, Version 2.0 (the "License");
# you may not use this file except in compliance with the License.
# You may obtain a copy of the License at
#
#   http://www.apache.org/licenses/LICENSE-2.0
#
# Unless required by applicable law or agreed to in writing, software
# distributed under the License is distributed on an "AS IS" BASIS,
# WITHOUT WARRANTIES OR CONDITIONS OF ANY KIND, either express or implied.
# See the License for the specific language governing permissions and
# limitations under the License.

main() {
  # Parse command-line arguments
  USER_INSTALL=false
  VERSION=""
  GITHUB_BASE_URL="https://github.com"
  GITHUB_API_URL="https://api.github.com"
  while [ $# -gt 0 ]; do
    case "$1" in
      --user)
        USER_INSTALL=true
        shift
        ;;
      --version)
        if [ -z "$2" ]; then
          echo "Error: --version requires a value (e.g. --version 0.5.6 or --version v0.5.6)"
          exit 1
        fi
        VERSION="$2"
        shift 2
        ;;
      --version=*)
        VERSION="${1#--version=}"
        if [ -z "$VERSION" ]; then
          echo "Error: --version requires a value (e.g. --version=0.5.6)"
          exit 1
        fi
        shift
        ;;
      --vfox-installer-github-base-url=*)
        GITHUB_BASE_URL="${1#--vfox-installer-github-base-url=}"
        GITHUB_BASE_URL="${GITHUB_BASE_URL%/}"
        case "$GITHUB_BASE_URL" in
          https://github.com | http://github.com | */https://github.com | */http://github.com)
            GITHUB_API_URL="${GITHUB_BASE_URL%github.com}api.github.com"
            ;;
          *)
            GITHUB_API_URL="$GITHUB_BASE_URL"
            ;;
        esac
        shift
        ;;
      *)
        echo "Unknown argument: $1"
        echo "Usage: $0 [--user] [--version <version>] [--vfox-installer-github-base-url=<url>]"
        exit 1
        ;;
    esac
  done

  # Strip a leading 'v' from a user-supplied version (we add it back when needed)
  if [ -n "$VERSION" ]; then
    VERSION="${VERSION#v}"
  fi

  # Detect if running in Termux
  IS_TERMUX=false
  case "${HOME:-}" in
    *com.termux*)
      IS_TERMUX=true
      echo "Detected Termux environment"
      ;;
  esac

  # Set installation directory and sudo command based on environment
  if [ "$USER_INSTALL" = true ]; then
    INSTALL_DIR="${HOME}/.local/bin"
    SUDO_CMD=""
    echo "Installing to user directory: $INSTALL_DIR"
  elif [ "$IS_TERMUX" = true ]; then
    INSTALL_DIR="${PREFIX}/bin"
    SUDO_CMD=""
  else
    INSTALL_DIR="/usr/local/bin"
    # Check if sudo is available
    if command -v sudo &>/dev/null; then
      SUDO_CMD="sudo"
    else
      SUDO_CMD=""
    fi
  fi

  # Check if curl or wget is installed
  if command -v curl &>/dev/null; then
    DOWNLOAD_CMD="curl -LO"
    API_CMD="curl --silent"
  elif command -v wget &>/dev/null; then
    DOWNLOAD_CMD="wget"
    API_CMD="wget -qO-"
  else
    echo "Neither curl nor wget was found. Please install one of them and try again."
    exit 1
  fi

  # Get the version: use the user-specified one if provided, otherwise fetch latest
  if [ -n "$VERSION" ]; then
    if [ -n "${GITHUB_TOKEN}" ] && [ "$GITHUB_API_URL" = "https://api.github.com" ]; then
      API_RESPONSE=$($API_CMD --header "Authorization: Bearer ${GITHUB_TOKEN}" "${GITHUB_API_URL}/repos/version-fox/vfox/releases/tags/v${VERSION}")
    else
      API_RESPONSE=$($API_CMD "${GITHUB_API_URL}/repos/version-fox/vfox/releases/tags/v${VERSION}")
    fi
  elif [ -n "${GITHUB_TOKEN}" ] && [ "$GITHUB_API_URL" = "https://api.github.com" ]; then
    API_RESPONSE=$($API_CMD --header "Authorization: Bearer ${GITHUB_TOKEN}" "${GITHUB_API_URL}/repos/version-fox/vfox/releases/latest")
  else
    API_RESPONSE=$($API_CMD "${GITHUB_API_URL}/repos/version-fox/vfox/releases/latest")
  fi

  # Check if the response contains an error message
  if echo "$API_RESPONSE" | grep -q '"message":'; then
    echo "GitHub API Error:"
    echo "$API_RESPONSE"
    exit 1
  fi

  RESOLVED_VERSION=$(echo "$API_RESPONSE" | grep '"tag_name":' | sed -E 's/.*"([^"]+)".*/\1/' | cut -c 2-)
  if [ -z "$RESOLVED_VERSION" ]; then
    if [ -n "$VERSION" ]; then
      echo "Failed to find vfox version v${VERSION} on GitHub. Please verify the version exists at ${GITHUB_BASE_URL}/version-fox/vfox/releases."
    else
      echo "Failed to get the latest version. Please check your network connection and try again."
    fi
    exit 1
  fi
  VERSION="$RESOLVED_VERSION"
  echo "Installing vfox v$VERSION ..."

  # Check if the OS is supported
  OS_TYPE=$(uname -s | tr '[:upper:]' '[:lower:]')
  if [ "$OS_TYPE" = "darwin" ]; then
    OS_TYPE="macos"
  fi

  ARCH_TYPE=$(uname -m)

  if [ "$ARCH_TYPE" = "arm64" ]; then
    ARCH_TYPE="aarch64"
  elif [ "$ARCH_TYPE" = "loongarch64" ]; then
    ARCH_TYPE="loong64"
  fi

  FILENAME="vfox_${VERSION}_${OS_TYPE}_${ARCH_TYPE}"
  TAR_FILE="${FILENAME}.tar.gz"

  echo "${GITHUB_BASE_URL}/version-fox/vfox/releases/download/v${VERSION}/${TAR_FILE}"
  $DOWNLOAD_CMD "${GITHUB_BASE_URL}/version-fox/vfox/releases/download/v${VERSION}/${TAR_FILE}"

  if ! tar -zxvf "$TAR_FILE"; then
    echo "Failed to extract vfox binary. Please check if the downloaded file is a valid tar.gz file."
    exit 1
  fi

  # Create installation directory
  if ! $SUDO_CMD mkdir -p "$INSTALL_DIR"; then
    echo "Failed to create $INSTALL_DIR directory. Please check your permissions and try again."
    exit 1
  fi

  if [ ! -d "$INSTALL_DIR" ]; then
    echo "$INSTALL_DIR is not a directory. Please make sure it is a valid directory path."
    exit 1
  fi

  if ! $SUDO_CMD mv "${FILENAME}/vfox" "$INSTALL_DIR"; then
    echo "Failed to move vfox to $INSTALL_DIR. Please check your permissions and try again."
    exit 1
  fi
  rm "$TAR_FILE"
  rm -rf "$FILENAME"
  echo "vfox installed successfully!"

  # Check and update PATH if installing to user directory
  if [ "$USER_INSTALL" = true ]; then
    # Check if ~/.local/bin is in PATH using POSIX-compliant pattern matching
    case ":$PATH:" in
      *":$INSTALL_DIR:"*)
        echo "$INSTALL_DIR is already in your PATH."
        ;;
      *)
        echo ""
        echo "WARNING: $INSTALL_DIR is not in your PATH."
        echo "To add it to your PATH, run one of the following commands based on your shell:"
        echo ""

        # Common export command for bash/zsh. It's printed for the user to run, so
        # $HOME and $PATH stay unexpanded.
        # shellcheck disable=SC2016
        PATH_EXPORT_CMD='export PATH="$HOME/.local/bin:$PATH"'

        # Detect the current shell more reliably than using $SHELL alone
        if command -v ps >/dev/null 2>&1; then
          CURRENT_SHELL=$(ps -p "$$" -o comm= 2>/dev/null | tr -d ' ')
        fi
        if [ -z "$CURRENT_SHELL" ] && [ -n "$SHELL" ]; then
          CURRENT_SHELL=$(basename "$SHELL")
        fi

        case "$CURRENT_SHELL" in
          bash)
            echo "  For bash:"
            echo "    echo '$PATH_EXPORT_CMD' >> ~/.bashrc"
            echo "    source ~/.bashrc"
            ;;
          zsh)
            echo "  For zsh:"
            echo "    echo '$PATH_EXPORT_CMD' >> ~/.zshrc"
            echo "    source ~/.zshrc"
            ;;
          fish)
            echo "  For fish:"
            echo "    # Run this in a fish shell:"
            echo "    fish_add_path $INSTALL_DIR"
            echo "    # Or persist it by adding this line to your config:"
            echo "    echo 'fish_add_path $INSTALL_DIR' >> ~/.config/fish/config.fish"
            ;;
          *)
            echo "  For bash/zsh:"
            echo "    echo '$PATH_EXPORT_CMD' >> ~/.bashrc  # or ~/.zshrc"
            echo "    source ~/.bashrc  # or source ~/.zshrc"
            ;;
        esac
        echo ""
        echo "Or manually add $INSTALL_DIR to your PATH in your shell's configuration file."
        ;;
    esac
  fi
}

main "$@"
VFOX_INSTALL_SH
}

run_probe
