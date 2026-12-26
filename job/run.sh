#!/usr/bin/env bash
# Pull request 1205 on Windows: entries of path.preserve and of an active virtualenv or conda environment in front of vfox's directories
# while PATH holds no vfox directory yet. vfox-base = main (first parent of the merge), vfox-main = the merge with the pull request.
# Git Bash first, then pwsh and Windows PowerShell 5.1.
set -u
unset VFOX_HOME __VFOX_PID __VFOX_SHELL __VFOX_CURTMPPATH __VFOX_ORIG_PATH __VFOX_INITIALIZED VIRTUAL_ENV CONDA_PREFIX
(cd "$VERIFY_SRC" && git log -1 --format='pull request tree: %h %s' | cut -c1-110 && git fetch -q --deepen=1 origin && git checkout -q HEAD^1 \
  && git log -1 --format='main tree: %h %s' | cut -c1-110 && go build -o "$VERIFY_BIN/vfox-base$(go env GOEXE)" . && git checkout -q -)
echo "os: $VERIFY_OS"
"$VERIFY_BIN/vfox-base.exe" --version; "$VERIFY_BIN/vfox-main.exe" --version
for s in pwsh powershell; do echo "$s $("$s" -NoLogo -NoProfile -Command '$PSVersionTable.PSVersion.ToString()' | tr -d '\r')"; done
command -v python python3 py 2>&1 | head -3
python --version 2>&1 | head -1
cp "$VERIFY_JOB/bb-win.sh" "$VERIFY_JOB/pwsh-win.ps1" "$RUNNER_TEMP/"
cd "$RUNNER_TEMP" || exit 1
timeout 1500 bash ./bb-win.sh
echo "[bb] exit $?"
