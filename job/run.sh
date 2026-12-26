#!/usr/bin/env bash
# Pull request 1202, second look. Binaries: vfox-base (main), vfox-main (the pull request merged into main),
# vfox-issue (main plus the change the issue suggests), vfox-mut (the pull request with one mutant: the closure is made only on the first install).
#  1. `vfox use -s` after the profile was read twice
#  2. how many times one prompt runs `vfox env`, and what a prompt costs, after a reload with a prompt that wraps the hook
#  3. facts about the prompt that the hook leaves behind, strict mode
#  4. what the wrapped prompt sees in $? and $LASTEXITCODE
#  5. two chained reloads (venv style prompt, then editor style prompt)
set -u
unset VFOX_HOME __VFOX_PID __VFOX_SHELL __VFOX_CURTMPPATH __VFOX_ORIG_PATH __VFOX_INITIALIZED
JOB="$PWD"
win=0
if [ "${RUNNER_OS:-}" = Windows ]; then win=1; fi
export HOME="$RUNNER_TEMP/home"
mkdir -p "$HOME"
if [ $win = 1 ]; then export USERPROFILE="$(cygpath -w "$HOME")"; fi
np() { if [ $win = 1 ]; then cygpath -m "$1"; else printf '%s' "$1"; fi; }
plain() { sed 's/\x1b\[[0-9;]*m//g; s/\r$//'; }
shells=(pwsh)
if [ $win = 1 ]; then shells=(pwsh powershell); fi
ps_version() { "$1" -NoLogo -NoProfile -Command '$PSVersionTable.PSVersion.ToString()' | tr -d '\r'; }
SRC="$VERIFY_SRC"

(cd "$SRC" && MERGE=$(git rev-parse HEAD) && git fetch -q --deepen=1 origin && git checkout -q HEAD^1 \
  && go build -o "$VERIFY_BIN/vfox-base$(go env GOEXE)" . \
  && git apply "$JOB/issue-variant.patch" && go build -o "$VERIFY_BIN/vfox-issue$(go env GOEXE)" . \
  && git checkout -q -f "$MERGE" && git clean -fdq \
  && git apply "$JOB/mut-closure-once-per-process.patch" && go build -o "$VERIFY_BIN/vfox-mut$(go env GOEXE)" . \
  && git checkout -q -f "$MERGE" && echo "built vfox-base, vfox-issue and vfox-mut")
export PATH="$(if [ $win = 1 ]; then cygpath -u "$VERIFY_BIN"; else echo "$VERIFY_BIN"; fi):$PATH"
echo "os: $VERIFY_OS"
for b in base main issue mut; do vfox-$b --version; done
for s in "${shells[@]}"; do echo "$s $(ps_version "$s")"; done
cd "$HOME" || exit 1

cat > demo.lua <<'LUA'
PLUGIN = {name = "demo", version = "0.0.1", description = "plugin for the report"}
function PLUGIN:Available(ctx) return {{version = "2.0.0"}, {version = "1.0.0"}} end
function PLUGIN:PreInstall(ctx) return {version = ctx.version} end
function PLUGIN:EnvKeys(ctx) return {{key = "DEMO_VERSION", value = ctx.main.version}} end
LUA
vfox-main add --source "$(np "$PWD/demo.lua")" demo 2>&1 | plain | tail -1
vfox-main install -y demo@1.0.0 2>&1 | plain | tail -1
vfox-main install -y demo@2.0.0 2>&1 | plain | tail -1
( eval "$(vfox-main activate bash)"; vfox-main use -g demo@1.0.0 2>&1 | plain | tail -1 )
mkdir -p "$HOME/project"
printf '[tools]\ndemo = "2.0.0"\n' > "$HOME/project/.vfox.toml"
for who in base main issue mut; do
  printf 'function prompt { "theme> " }\nInvoke-Expression "$(vfox-%s activate pwsh)"\n' $who > profile-theme-$who.ps1
  printf 'Invoke-Expression "$(vfox-%s activate pwsh)"\n' $who > profile-plain-$who.ps1
done
# the stand-in for vfox that counts its runs
if [ $win = 1 ]; then
  stub="$HOME/vfox-stub.cmd"; printf '@echo $env:HOOK_RUNS=1+$env:HOOK_RUNS;\r\n' > "$stub"
else
  stub="$HOME/vfox-stub"; printf '#!/bin/sh\necho "\\$env:HOOK_RUNS=1+\\$env:HOOK_RUNS;"\n' > "$stub"; chmod +x "$stub"
fi
label() { case $1 in base) echo "main (without the PR)";; main) echo "the PR merged into main";; issue) echo "main + the change suggested in the issue";; mut) echo "the PR with the closure made only on the first install";; esac; }
run() {
  local s=$1 limit=$2 script=$3; shift 3
  timeout "$limit" "$s" -NoLogo -NoProfile -ExecutionPolicy Bypass -File "$(np "$JOB/$script")" "$@" 2>&1 | plain | cut -c1-400
  echo "[exit ${PIPESTATUS[0]}]"
}
root="$(np "$PWD")"
for s in "${shells[@]}"; do
  echo; echo "################ $s $(ps_version "$s")"
  for who in base main issue; do
    echo "=== 1. vfox use -s after the profile (own prompt) was read twice: $(label $who)"
    run "$s" 120 session-use.ps1 -Root "$root" -ProfileFile "$(np "$PWD/profile-theme-$who.ps1")" -Who $who
  done
  for who in base main; do
    echo "=== 2a. runs of vfox env per prompt, prompt replaced by the profile: $(label $who)"
    run "$s" 120 session-count.ps1 -Root "$root" -Who $who -Stub "$(np "$stub")" -Style replaced
    echo "=== 2b. runs of vfox env per prompt, prompt that calls the old one (venv, conda, editor): $(label $who)"
    run "$s" 120 session-count.ps1 -Root "$root" -Who $who -Stub "$(np "$stub")" -Style chained
    echo "=== 2c. time of one prompt with the real vfox: $(label $who)"
    run "$s" 240 session-time.ps1 -Root "$root" -ProfileFile "$(np "$PWD/profile-plain-$who.ps1")"
    echo "=== 3. what the hook leaves behind: $(label $who)"
    run "$s" 120 session-facts.ps1 -Root "$root" -ProfileFile "$(np "$PWD/profile-plain-$who.ps1")"
    echo "=== 4. what the wrapped prompt sees in \$? and \$LASTEXITCODE: $(label $who)"
    run "$s" 120 session-status.ps1 -Root "$root" -ProfileFile "$(np "$PWD/profile-plain-$who.ps1")"
  done
  for who in base main mut issue; do
    echo "=== 5. two chained reloads: $(label $who)"
    run "$s" 240 session-chain2.ps1 -Root "$root" -ProfileFile "$(np "$PWD/profile-plain-$who.ps1")"
  done
done
echo "[bb2] done"
