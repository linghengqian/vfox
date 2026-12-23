#!/usr/bin/env bash
# probe for version-fox/vfox#1028: install.sh --user prints the PATH hint for bash, whatever the login shell is
# platforms: linux macos
#
# The installer under test is the copy of install.sh at 61aac246 that is embedded below.
# PROBE_INSTALL_SH=/path/to/install.sh runs the probe against another copy, for example one with a fix.
# Nothing is downloaded: curl is replaced by a stand-in that answers the GitHub API call and writes a tiny
# release archive. A machine without a working ps gets a stand-in for ps as well (see the note in the output).
. "${PROBE_LIB:?run this through probe/run-probes.sh}"
newcase hint

# --- the installer under test, in the project directory as install.sh (the issue downloads it with curl -O)
if [ -n "${PROBE_INSTALL_SH:-}" ]; then
  cp "$PROBE_INSTALL_SH" "$CASE/proj/install.sh"
else
  cat >"$CASE/proj/install.sh" <<'VFOX_INSTALL_SH_AT_61AAC246'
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
VFOX_INSTALL_SH_AT_61AAC246
fi

# --- stand-ins, found first on PATH
BIN=$CASE/bin
SILENT=$CASE/silent-ps
mkdir -p "$BIN" "$SILENT"

cat >"$BIN/curl" <<'EOF'
#!/bin/sh
# stand-in for curl: answers the GitHub API call and writes a tiny release archive named like the URL
for url; do :; done
case "$url" in
  */releases/latest | */releases/tags/*)
    echo '  "tag_name": "v1.1.1",'
    ;;
  */releases/download/*)
    file=${url##*/}
    dir=${file%.tar.gz}
    mkdir "$dir" || exit 1
    printf '#!/bin/sh\necho vfox stand-in\n' >"$dir/vfox"
    chmod +x "$dir/vfox"
    tar -czf "$file" "$dir"
    rm -rf "$dir"
    ;;
  *)
    echo "curl stand-in: unexpected URL $url" >&2
    exit 1
    ;;
esac
EOF
chmod +x "$BIN/curl"

# a ps that prints nothing and fails: what install.sh sees where ps is missing or does not know -p (BusyBox)
cat >"$SILENT/ps" <<'EOF'
#!/bin/sh
exit 1
EOF
chmod +x "$SILENT/ps"

if ! ps -p "$$" -o comm= >/dev/null 2>&1; then
  cat >"$BIN/ps" <<'EOF'
#!/bin/sh
# stand-in for procps on a machine without ps: only  ps -p PID -o comm=  (the name of the process)
if [ "$1" = -p ] && [ "$3" = -o ] && [ "$4" = comm= ]; then
  cat "/proc/$2/comm"
else
  exit 1
fi
EOF
  chmod +x "$BIN/ps"
  echo "(note: no working ps on this machine; the stand-in prints /proc/PID/comm, which is what procps prints for -o comm=)"
fi
PATH=$BIN:$PATH
export PATH

# run_installer SHELL HOME PATH-PREFIX: the issue's command, its output without the file list that tar prints
run_installer() {
  local sh=$1 home=$2 pfx=$3
  shift 3
  rm -rf "$home"
  mkdir -p "$home"
  echo "\$ SHELL=$sh HOME=$home bash install.sh --user"
  env SHELL="$sh" HOME="$home" GITHUB_TOKEN= PATH="$pfx$PATH" bash install.sh --user >"$CASE/out.txt" 2>&1
  local rc=$?
  grep -v -E '^(x )?vfox_1\.1\.1_' "$CASE/out.txt"
  echo "[exit $rc]"
}

# heading SHELL [PATH-PREFIX] [pipe]: the heading ("For bash:") of the hint that the installer prints
heading() {
  local sh=$1 pfx=${2:-} mode=${3:-file}
  local home=$CASE/home-matrix
  rm -rf "$home"
  mkdir -p "$home"
  if [ "$mode" = pipe ]; then
    cat install.sh | env SHELL="$sh" HOME="$home" GITHUB_TOKEN= PATH="$pfx$PATH" bash -s -- --user 2>&1 | grep '^  For ' | sed 's/^  //'
  else
    env SHELL="$sh" HOME="$home" GITHUB_TOKEN= PATH="$pfx$PATH" bash install.sh --user 2>&1 | grep '^  For ' | sed 's/^  //'
  fi
}

# matrix TITLE [PATH-PREFIX] [pipe]
matrix() {
  local title=$1 pfx=${2:-} mode=${3:-file} sh label
  section "$title"
  for sh in /bin/bash /usr/bin/zsh /usr/bin/fish /bin/sh ""; do
    label=$sh
    [ -n "$label" ] || label="(empty)"
    printf 'SHELL=%-20s %s\n' "$label" "$(heading "$sh" "$pfx" "$mode")"
  done
}

section 'what the check of install.sh asks: ps -p "$$" -o comm=   ($$ is the shell that runs the installer)'
printf '%s\n' 'ps -p "$$" -o comm=' >detect.sh
show cat detect.sh
show bash detect.sh

section 'the issue: the login shell is fish, the installer is started by bash, ~/.local/bin is not on the PATH'
run_installer /usr/bin/fish "$CASE/home-fish" ""

section 'the same with the login shell zsh'
run_installer /usr/bin/zsh "$CASE/home-zsh" ""

section 'control: the issue run again, but ps prints nothing (as on a machine without ps): the hint follows $SHELL'
run_installer /usr/bin/fish "$CASE/home-fish-control" "$SILENT:"

matrix 'heading of the hint by login shell: bash install.sh --user'
matrix 'heading of the hint by login shell: cat install.sh | bash -s -- --user   (stands in for the curl pipeline of the docs)' "" pipe
matrix 'control, ps prints nothing (as without ps): the hint follows $SHELL' "$SILENT:"
