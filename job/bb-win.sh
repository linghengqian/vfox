# Git Bash scenarios. Every scenario runs once per binary, each in its own home.
set +e
unset VFOX_HOME __VFOX_PID __VFOX_SHELL __VFOX_CURTMPPATH __VFOX_ORIG_PATH __VFOX_INITIALIZED VIRTUAL_ENV CONDA_PREFIX
ORIGPATH=$PATH
plain() { sed 's/\x1b\[[0-9;]*m//g; s/\r$//'; }
np() { cygpath -m "$1"; }

# newhome WHO NAME: a fresh home with vfox.exe of that binary first in PATH
newhome() {
  H="$(cygpath -u "$RUNNER_TEMP")/h-$2-$1"
  rm -rf "$H"; mkdir -p "$H/bin" "$H/proj/app" "$H/kept" "$H/other" "$H/conda/Scripts" "$H/conda/Library/bin"
  cp "$VERIFY_BIN/vfox-$1.exe" "$H/bin/vfox.exe"
  export HOME="$H" USERPROFILE="$(cygpath -w "$H")"
  unset VIRTUAL_ENV CONDA_PREFIX __VFOX_PID __VFOX_SHELL __VFOX_CURTMPPATH __VFOX_ORIG_PATH __VFOX_INITIALIZED
  export PATH="$H/bin:$ORIGPATH"
  base=$PATH
  cat > "$H/demo.lua" <<'LUA'
PLUGIN = {name = "demo", version = "0.0.1", description = "plugin for the report"}
function PLUGIN:Available(ctx) return {{version = "1.0.0"}} end
function PLUGIN:PreInstall(ctx) return {version = ctx.version} end
function PLUGIN:EnvKeys(ctx) return {{key = "PATH", value = ctx.path}} end
LUA
  vfox add --source "$(np "$H/demo.lua")" demo > /dev/null 2>&1
  vfox install -y demo@1.0.0 > /dev/null 2>&1
  printf '[tools]\ndemo = "1.0.0"\n' > "$H/proj/app/.vfox.toml"
  mkdir -p "$H/.vfox"
}
globalsel() { ( eval "$(vfox activate bash)"; vfox use -g demo@1.0.0 2>&1 | plain | tail -1 ); }
config() { { echo "path:"; [ -n "$2" ] && echo "  mode: $2"; echo "  preserve: [$1]"; } > "$HOME/.vfox/config.yaml"; }
prompt() { _vfox_hook; }
# order: the entries of PATH that matter, in order
order() {
  printf '%s\n' "$PATH" | tr ':' '\n' | tr '\\' '/' | tr 'A-Z' 'a-z' | awk '
    /\/\.vfox\/.*sdks\/demo(\/bin)?\/?$/ { print "<vfox SDK>"; next }
    /\/kept\/?$/ { print "kept"; next }
    /\/venv\/(scripts|bin)\/?$/ { print "venv"; next }
    /\/conda(\/scripts|\/library\/bin)?\/?$/ { print "conda"; next }
    /\/other\/?$/ { print "other"; next }' | tr '\n' ' '
  echo
}
# both TITLE FUNCTION: run the scenario with each binary and compare the printed lines
both() {
  local title=$1 fn=$2 who out_base out_main
  echo; echo "################ $title"
  for who in base main; do
    out=$( newhome $who "$fn"; "$fn" 2>&1 | plain )
    eval "out_$who=\$out"
    [ $who = base ] && echo "== main (without the PR)" || echo "== the PR merged into main"
    echo "$out"
  done
  [ "$out_base" = "$out_main" ] && echo "=> same output" || echo "=> DIFFERENT"
}

W1() {
  globalsel > /dev/null; config '"~/kept"' ""
  ( export PATH="$HOME/kept:$base"; eval "$(vfox activate bash)"; prompt; prompt; printf 'W1 path.preserve before activate:        '; order )
}
W1b() {
  globalsel > /dev/null; config '"$USERPROFILE/KEPT"' ""
  ( export PATH="$HOME/kept:$base"; eval "$(vfox activate bash)"; prompt; prompt; printf 'W1b preserve spelled $USERPROFILE/KEPT:  '; order )
}
W1c() {
  globalsel > /dev/null; config "'$(cygpath -w "$HOME")\\kept'" ""
  ( export PATH="$HOME/kept:$base"; eval "$(vfox activate bash)"; prompt; prompt; printf 'W1c preserve spelled with backslashes:   '; order )
}
shown() { # a value with the home directory written as ~, in lower case
  local v h1 h2
  v=$(printf '%s' "$1" | tr 'A-Z' 'a-z'); h1=$(printf '%s' "$HOME" | tr 'A-Z' 'a-z'); h2=$(cygpath -w "$HOME" | tr 'A-Z' 'a-z')
  v=${v//"$h1"/\~}; v=${v//"$h2"/\~}; printf '%s' "$v"
}
W2() {
  globalsel > /dev/null
  python -m venv "$(np "$HOME/venv")" > /dev/null 2>&1 || { echo "no python"; return; }
  ( source "$HOME/venv/Scripts/activate"
    printf 'VIRTUAL_ENV in bash:                     %s\n' "$(shown "$VIRTUAL_ENV")"
    printf 'VIRTUAL_ENV seen by a native process:    %s\n' "$(shown "$(cmd //c 'echo %VIRTUAL_ENV%' | tr -d '\r')")"
    eval "$(vfox activate bash)"; prompt; prompt; printf 'W2 python venv active before activate:   '; order )
}
W3() {
  globalsel > /dev/null
  python -m venv "$(np "$HOME/venv")" > /dev/null 2>&1 || { echo "no python"; return; }
  ( eval "$(vfox activate bash)"; prompt; source "$HOME/venv/Scripts/activate"; prompt; cd "$HOME/proj/app"; prompt; printf 'W3 python venv activated after vfox:     '; order )
}
W4() {
  globalsel > /dev/null; mkdir -p "$HOME/venv/Scripts"
  ( export VIRTUAL_ENV="$HOME/venv" PATH="$HOME/venv/Scripts:$base"; eval "$(vfox activate bash)"; prompt; prompt; printf 'W4 hand-made venv, VIRTUAL_ENV in /c/ form: '; order )
}
W5() {
  globalsel > /dev/null
  ( export CONDA_PREFIX="$HOME/conda" PATH="$HOME/conda/Library/bin:$HOME/conda/Scripts:$HOME/conda:$base"; eval "$(vfox activate bash)"; prompt; prompt; printf 'W5 conda env active before activate:     '; order )
}
W6() {
  globalsel > /dev/null; config '"~/kept"' ""
  ( export PATH="$base"; eval "$(vfox activate bash)"; prompt; export PATH="$HOME/kept:$PATH"; prompt; prompt; printf 'W6 control: kept added after activate:   '; order )
}
W7() {
  globalsel > /dev/null
  ( export PATH="$HOME/other:$base"; eval "$(vfox activate bash)"; prompt; prompt; printf 'W7 nothing preserved, other in front:    '; order )
}
W8() {
  globalsel > /dev/null; config '"~/kept"' aggressive
  ( export PATH="$HOME/kept:$HOME/other:$base"; eval "$(vfox activate bash)"; prompt; prompt; printf 'W8 mode aggressive, kept and other:      '; order )
}
W9() {
  globalsel > /dev/null; config '"~/kept"' legacy
  ( export PATH="$HOME/kept:$HOME/other:$base"; eval "$(vfox activate bash)"; prompt; prompt; printf 'W9 mode legacy, kept and other:          '; order )
}
for s in W1 W1b W1c W2 W3 W4 W5 W6 W7 W8 W9; do both "$s" $s; done

echo; echo "################ PowerShell (pwsh 7 and Windows PowerShell 5.1)"
for shell in pwsh powershell; do
  for who in base main; do
    newhome $who "ps-$shell"
    echo "== $shell, $([ $who = base ] && echo 'main (without the PR)' || echo 'the PR merged into main')"
    HOME_W=$(cygpath -w "$HOME")
    "$shell" -NoLogo -NoProfile -ExecutionPolicy Bypass -File "$(np "$RUNNER_TEMP/pwsh-win.ps1")" -HomeDir "$HOME_W" 2>&1 | plain
  done
done
