#!/usr/bin/env bash
# `vfox add <name>` for every entry of plugins/ of the registry with the released vfox (1.1.1), one throwaway home each,
# on the OS of the runner. Prints one line per plugin.
set -u
run_to() { local t=$1; shift; "$@" & local p=$!; ( sleep "$t"; kill "$p" 2>/dev/null ) & local w=$!; wait "$p"; local rc=$?; kill "$w" 2>/dev/null; return $rc; }
strip() { sed 's/\x1b\[[0-9;]*[a-zA-Z]//g'; }
echo "runner: $VERIFY_OS"
vfox --version
reg="$VERIFY_REPOS/vfox-plugins"
git -C "$reg" log -1 --format='registry HEAD %h %cI'
names=$(ls "$reg/plugins" | sed 's/\.json$//' | grep -v '^index$')
ok=0; bad=0
for n in $names; do
  h="$RUNNER_TEMP/home-$n"; mkdir -p "$h"
  export HOME="$h" USERPROFILE="$(command -v cygpath >/dev/null 2>&1 && cygpath -w "$h" || echo "$h")"
  unset VFOX_HOME
  s=$(date +%s)
  run_to 90 vfox add "$n" > "$h/add.out" 2>&1
  rc=$?
  e=$(date +%s)
  ver=$(strip < "$h/add.out" | grep -E '^Version ' | head -1 | tr -s ' ')
  err=$(strip < "$h/add.out" | grep -v -E '^(Fetching|Validating|Plugin info|Name|Version|Homepage|Desc|Add )' | head -2 | tr '\n' '|' | cut -c1-200)
  printf '%-24s rc=%-3s %3ss  %s %s\n' "$n" "$rc" "$((e-s))" "$ver" "$err"
  if [ "$rc" = 0 ]; then ok=$((ok+1)); else bad=$((bad+1)); fi
done
echo "added: $ok, failed: $bad"
