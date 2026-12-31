set -u
T="$RUNNER_TEMP/s"; mkdir -p "$T"; cd "$T"
S="$VERIFY_REPOS/vfox-python"
git -C "$S" fetch -q origin pull/116/head
git -C "$S" archive --format=zip -o "$T/main.zip" HEAD
git -C "$S" archive --format=zip -o "$T/pr.zip" FETCH_HEAD
mkdir "$T/src"; (cd "$T/src" && unzip -q "$T/pr.zip")
export HOME="$T/h"; mkdir -p "$HOME"; cd "$HOME"
Z="$T/pr.zip"
if [ "$VERIFY_OS" = windows-latest ]; then export USERPROFILE=$(cygpath -w "$HOME"); export VFOX_HOME="$USERPROFILE\\.vfox"; Z=$(cygpath -w "$Z"); PY=3.12.10; else PY=3.12.11; export VFOX_HOME="$HOME/.vfox"; fi
vfox --version
echo "=== plugin test"; vfox plugin test "$T/src" >"$T/o.log" 2>&1; echo "exit $?  PASS files: $(grep -c '^PASS tests/' "$T/o.log")"; grep -E '^FAIL |test files' "$T/o.log"
vfox add --source "$Z" python >/dev/null 2>&1 || echo "add failed"
vfox install python@$PY -y >"$T/o.log" 2>&1 || tail -5 "$T/o.log"
cat > "$T/common.sh" <<'EOS'
eval "$(vfox activate bash)"
use() { echo "\$ vfox use -g python@$PY"; vfox use -g python@$PY 2>&1; _vfox_hook; }
doctor() { echo "\$ vfox doctor"; vfox doctor 2>&1 | grep -i -E -A8 'shadow|runs instead|comes first|conda|pyenv' | head -20; }
who() { hash -r; echo "python -> $(command -v python)"; }
EOS
export PY T
bash -c 'source "$T/common.sh"; vfox use -g python@$PY' >/dev/null 2>&1
sh_() { echo; echo "######## $1"; bash -c "$2" 2>&1; }

if [ "$VERIFY_OS" = windows-latest ]; then
  mkdir -p "$HOME/.pyenv/pyenv-win/shims"; printf '@echo off\r\necho pyenv shim\r\n' > "$HOME/.pyenv/pyenv-win/shims/python.bat"
  sh_ "W1 pyenv-win shims added after vfox activate" 'source "$T/common.sh"; export PATH="$HOME/.pyenv/pyenv-win/shims:$PATH"; use; who; doctor'
  sh_ "W2 pyenv-win shims already on PATH at activation" 'export PATH="$HOME/.pyenv/pyenv-win/shims:$PATH"; source "$T/common.sh"; use; who'
else
  git clone -q --depth 1 https://github.com/pyenv/pyenv.git "$HOME/.pyenv"; mkdir -p "$HOME/.pyenv/versions/system-copy/bin"; ln -s "$(command -v python3)" "$HOME/.pyenv/versions/system-copy/bin/python"; echo system-copy > "$HOME/.pyenv/version"
  export PYENV_ROOT="$HOME/.pyenv"; export PATH="$HOME/.pyenv/bin:$PATH"; pyenv --version
  sh_ "P1 pyenv init after vfox activate (profile order that warns)" 'source "$T/common.sh"; eval "$(pyenv init - bash)"; use; who'
  sh_ "P2 the advice: pyenv init moved before vfox activate" 'eval "$(pyenv init - bash)"; source "$T/common.sh"; use; who; python --version'
fi

C="${CONDA:-}"
if [ -z "$C" ]; then
  case "$VERIFY_OS" in ubuntu-latest) A=Linux-x86_64 ;; *) A=MacOSX-arm64 ;; esac
  curl -fsSL -o "$T/mf.sh" "https://github.com/conda-forge/miniforge/releases/latest/download/Miniforge3-$A.sh" && bash "$T/mf.sh" -b -p "$HOME/miniforge3" >/dev/null 2>&1 && C="$HOME/miniforge3"
fi
if [ -n "$C" ]; then
  if [ "$VERIFY_OS" = windows-latest ]; then C=$(cygpath -u "$C"); HOOK='eval "$("$C/Scripts/conda.exe" shell.bash hook)"'; CB="$C"; else HOOK='eval "$("$C/bin/conda" shell.bash hook)"'; CB="$C/bin"; fi
  export C CB
  echo; echo "conda at $C: $("$CB"/conda --version 2>/dev/null || "$C/Scripts/conda.exe" --version)"
  sh_ "C1 conda base activated after vfox activate" 'source "$T/common.sh"; '"$HOOK"'; conda activate base; echo "CONDA_PREFIX=$CONDA_PREFIX"; use; who; doctor'
  sh_ "C2 conda hook and base before vfox activate" "$HOOK"'; conda activate base; source "$T/common.sh"; echo "CONDA_PREFIX=$CONDA_PREFIX"; use; who; doctor'
  sh_ "C3 conda bin on PATH after vfox activate, no environment active; then the advice" 'unset CONDA_PREFIX CONDA_DEFAULT_ENV CONDA_SHLVL; source "$T/common.sh"; export PATH="$CB:$PATH"; use; who; '"$HOOK"'; echo "\$ conda deactivate"; conda deactivate; _vfox_hook; who; echo "\$ conda config --set auto_activate_base false"; conda config --set auto_activate_base false; use; who'
else
  echo "conda install failed"
fi
