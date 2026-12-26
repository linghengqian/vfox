# Real-runner check of vfox-cmake HEAD with vfox 1.1.1 (VERIFY_BIN). Network: jsDelivr, cmake.org.
export RUNNER_TEMP="${RUNNER_TEMP:-/tmp}"
echo "runner=$VERIFY_OS"
case "$VERIFY_OS" in
  windows*)
    pwsh -NoProfile -NonInteractive -File "$(cygpath -w "$VERIFY_JOB/win.ps1")" 2>&1
    echo "--- same script in Windows PowerShell 5.1 is not repeated; pwsh 7 only"
    ;;
  *)
    export HOME="$RUNNER_TEMP/home1"; mkdir -p "$HOME"; unset VFOX_HOME
    W="$RUNNER_TEMP/cmake-check"; mkdir -p "$W"
    git -C "$VERIFY_REPOS/vfox-cmake" archive --format=zip -o "$W/p.zip" HEAD
    uname -sm; vfox --version
    vfox add --source "$W/p.zip" cmake 2>&1 | tail -1
    eval "$(vfox activate bash)"
    echo "=== U1. install 3.31.6 (real download), use -g, env"
    vfox install --yes cmake@3.31.6 2>&1 | tail -4
    ls "$HOME/.vfox/cache/cmake"/v-3.31.6/
    ls "$HOME/.vfox/cache/cmake"/v-3.31.6/*/ | head
    vfox use -g cmake@3.31.6 2>&1 | tail -2
    eval "$(vfox env -s bash)"
    command -v cmake; cmake --version | head -1
    echo "PATH head: $(echo "$PATH" | tr ':' '\n' | head -3 | tr '\n' ' ')"
    echo "=== U2. link --detect on the runner's own PATH (Homebrew / system cmake)"
    export HOME="$RUNNER_TEMP/home2"; mkdir -p "$HOME"
    vfox add --source "$W/p.zip" cmake 2>&1 | tail -1
    eval "$(vfox activate bash)"
    type -a cmake 2>&1 | head -5
    for c in $(type -ap cmake); do echo "$c -> $(readlink "$c" 2>/dev/null || echo 'not a link')"; done
    vfox link --detect cmake --yes 2>&1 | head -8
    LV=$(vfox list cmake 2>&1 | sed -n 's/.*cmake@\([0-9][^ ]*\).*/\1/p' | head -1)
    echo "linked version: $LV"
    if [ -n "$LV" ]; then
      vfox use -g "cmake@$LV" 2>&1 | tail -1
      echo "PATH before env: $(echo "$PATH" | tr ':' '\n' | head -4 | tr '\n' ' ')"
      eval "$(vfox env -s bash)"
      echo "PATH after env : $(echo "$PATH" | tr ':' '\n' | head -4 | tr '\n' ' ')"
    fi
    ;;
esac
