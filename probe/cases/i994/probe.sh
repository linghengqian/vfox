#!/usr/bin/env bash
# probe for version-fox/vfox#994: overlapping vfox use and vfox config runs lose changes silently
. "${PROBE_LIB:?run this through probe/run-probes.sh}"
newcase lostupdate

# Which tool survives, and how many keys, differs from run to run, so the transcript names neither.
# The issue gives no demo plugins ("any two plugins will do"); fakeplugin from the probe library makes two
# local ones that install without a network.
ESC=$(printf '\033')
plain() { tr -d '\r' | sed "s/${ESC}\[[0-9;]*m//g"; }
ROUNDS=40

section "setup: two installed SDKs, vfox activated"
for n in alpha beta; do
  fakeplugin "$n" 1.0.0
  if vfox add --source "$CASE/$n.lua" >/dev/null 2>&1 && vfox install -y "$n@1.0.0" >/dev/null 2>&1; then
    echo "$n@1.0.0 installed"
  else
    echo "$n: setup failed"
  fi
done
activate

# race_use FLAG FILE: run `vfox use FLAG alpha@1.0.0` and `vfox use FLAG beta@1.0.0` at the same time, from a
# missing FILE, until a round ends with one tool in FILE although both commands exited 0.
race_use() {
  local flag=$1 file=$2 round=1 n e1 e2
  while [ "$round" -le "$ROUNDS" ]; do
    rm -f "$file"
    ( vfox use "$flag" alpha@1.0.0 >"$CASE/o1" 2>&1; echo "exit $?" >>"$CASE/o1" ) &
    ( vfox use "$flag" beta@1.0.0 >"$CASE/o2" 2>&1; echo "exit $?" >>"$CASE/o2" ) &
    wait
    n=$(grep -c ' = ' "$file" 2>/dev/null)
    n=$((n + 0))
    e1=$(tail -n 1 "$CASE/o1")
    e2=$(tail -n 1 "$CASE/o2")
    if [ "$n" = 1 ] && [ "$e1" = "exit 0" ] && [ "$e2" = "exit 0" ]; then
      echo "a round that lost a selection: found"
      echo "--- shell 1: vfox use $flag alpha@1.0.0"
      plain <"$CASE/o1"
      echo "--- shell 2: vfox use $flag beta@1.0.0"
      plain <"$CASE/o2"
      echo "--- the tools file afterwards (the name of the tool that survived is replaced):"
      sed 's/^[a-z]* = /<sdk> = /' "$file" | grep -v '^$'
      return 0
    fi
    round=$((round + 1))
  done
  echo "a round that lost a selection: not found in $ROUNDS rounds"
  return 1
}

section "two overlapping vfox use -p (project .vfox.toml)"
race_use -p "$CASE/proj/.vfox.toml"

section "the SDK that was lost is not on PATH at the next prompt"
prompt
echo "links made by the two commands: $(ls .vfox/sdks | wc -l | tr -d ' ')"
echo "SDK directories on PATH after the prompt: $(echo "$PATH" | tr ':' '\n' | grep -c '/\.vfox/sdks/')"

section "two overlapping vfox use -g (global ~/.vfox/.vfox.toml)"
if [ "$PROBE_OS" = windows ]; then
  echo "skipped on Windows: use -g also writes the user's PATH in the registry"
else
  race_use -g "$HOME/.vfox/.vfox.toml"
fi

# cmdrun N KEY VALUE: one vfox config run in the background; its status goes to s$N, its output to c$N.
cmdrun() {
  ( vfox config "$2" "$3" >"$CASE/c$1" 2>&1; echo $? >"$CASE/s$1" ) &
}
kept_of_six() {
  local k=0
  [ "$(vfox config path.mode)" = legacy ] && k=$((k + 1))
  [ "$(vfox config legacyVersionFile.enable)" = false ] && k=$((k + 1))
  [ "$(vfox config gitignore.enable)" = false ] && k=$((k + 1))
  [ "$(vfox config diagnostics.onUse)" = false ] && k=$((k + 1))
  [ "$(vfox config registry.address)" = https://example.invalid/r ] && k=$((k + 1))
  [ "$(vfox config github.baseUrl)" = https://example.invalid/gh ] && k=$((k + 1))
  echo "$k"
}

section "six overlapping vfox config runs (config.yaml deleted before each round)"
round=1
found=no
while [ "$round" -le "$ROUNDS" ]; do
  rm -f "$HOME/.vfox/config.yaml"
  cmdrun 1 path.mode legacy
  cmdrun 2 legacyVersionFile.enable false
  cmdrun 3 gitignore.enable false
  cmdrun 4 diagnostics.onUse false
  cmdrun 5 registry.address https://example.invalid/r
  cmdrun 6 github.baseUrl https://example.invalid/gh
  wait
  kept=$(kept_of_six)
  if [ "$kept" -lt 6 ]; then
    found=yes
    break
  fi
  round=$((round + 1))
done
if [ "$found" = yes ]; then
  echo "a round that lost a key: found"
  echo "runs that exited with a status other than 0: $(cat "$CASE"/s1 "$CASE"/s2 "$CASE"/s3 "$CASE"/s4 "$CASE"/s5 "$CASE"/s6 | grep -vc '^0$')"
  echo "bytes printed by the six runs: $(cat "$CASE"/c1 "$CASE"/c2 "$CASE"/c3 "$CASE"/c4 "$CASE"/c5 "$CASE"/c6 | wc -c | tr -d ' ')"
  echo "exit statuses of the six runs: $(cat "$CASE"/s1 "$CASE"/s2 "$CASE"/s3 "$CASE"/s4 "$CASE"/s5 "$CASE"/s6 | tr '\n' ' ')"
  if [ "$(cat "$CASE"/c1 "$CASE"/c2 "$CASE"/c3 "$CASE"/c4 "$CASE"/c5 "$CASE"/c6 | wc -c | tr -d ' ')" != 0 ]; then
    echo "what the runs printed (distinct lines, cut at 300 characters):"
    cat "$CASE"/c1 "$CASE"/c2 "$CASE"/c3 "$CASE"/c4 "$CASE"/c5 "$CASE"/c6 | sort -u | cut -c1-300 | head -6
  fi
  echo "keys that were kept: fewer than 6"
else
  echo "a round that lost a key: not found in $ROUNDS rounds"
fi

section "the same six commands one after the other"
rm -f "$HOME/.vfox/config.yaml"
show vfox config path.mode legacy
show vfox config legacyVersionFile.enable false
show vfox config gitignore.enable false
show vfox config diagnostics.onUse false
show vfox config registry.address https://example.invalid/r
show vfox config github.baseUrl https://example.invalid/gh
echo "keys that were kept: $(kept_of_six) of 6"

section "two overlapping vfox config runs (path.mode and gitignore.enable)"
round=1
found=no
while [ "$round" -le "$ROUNDS" ]; do
  rm -f "$HOME/.vfox/config.yaml"
  cmdrun 1 path.mode legacy
  cmdrun 2 gitignore.enable false
  wait
  if [ "$(vfox config path.mode)" != legacy ] || [ "$(vfox config gitignore.enable)" != false ]; then
    found=yes
    break
  fi
  round=$((round + 1))
done
if [ "$found" = yes ]; then
  echo "a round that lost a key: found"
  echo "runs that exited with a status other than 0: $(cat "$CASE"/s1 "$CASE"/s2 | grep -vc '^0$')"
else
  echo "a round that lost a key: not found in $ROUNDS rounds"
fi
