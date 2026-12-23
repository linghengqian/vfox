#!/usr/bin/env bash
# probe for version-fox/vfox#1012: doctor says "No problems found." when an installed SDK's plugin fails to load
. "${PROBE_LIB:?run this through probe/run-probes.sh}"

# show with the vfox home written as ~ (the temporary directory differs on every run and every OS)
showq() {
  echo "\$ $*"
  "$@" >"$PROBE_TMP/out.txt" 2>&1
  local rc=$?
  sed -e 's|[^ "]*[/\\]\.vfox[/\\]|~/.vfox/|g' "$PROBE_TMP/out.txt"
  echo "[exit $rc]"
  return 0
}

# the PATH entries that `vfox env -s bash` puts below ~/.vfox/sdks, one per line
envpath() {
  echo '$ vfox env -s bash   # only the PATH entries below ~/.vfox/sdks are printed'
  vfox env -s bash >"$PROBE_TMP/env.txt" 2>&1
  local rc=$?
  tr ':' '\n' <"$PROBE_TMP/env.txt" | sed -n -e 's|^export PATH="||' -e 's|^.*/\.vfox/sdks/|~/.vfox/sdks/|p'
  echo "[exit $rc]"
}

# quiet setup step: say something only when it fails
setup() {
  "$@" >"$PROBE_TMP/setup.txt" 2>&1 || {
    echo "setup failed: $*"
    cat "$PROBE_TMP/setup.txt"
  }
}

main() {
  newcase plugin-load-failure

  # two plugins alpha and beta, like the test plugin of the issue (fakeplugin is its portable form)
  fakeplugin alpha 1.0.0 1.1.0 2.0.0
  fakeplugin beta 1.0.0 1.1.0 2.0.0

  # a shell that went through `vfox activate`: `vfox use` needs one, and `vfox doctor` reports path.not-activated without it
  activate

  setup vfox add --source "$CASE/alpha.lua"
  setup vfox add --source "$CASE/beta.lua"
  setup vfox install -y alpha@1.0.0 alpha@1.1.0 alpha@2.0.0
  setup vfox install -y beta@1.0.0 beta@1.1.0 beta@2.0.0
  setup vfox use -g alpha@1.0.0
  setup vfox use -g beta@1.0.0

  section "healthy"
  show vfox doctor
  show vfox list
  show vfox current
  envpath

  section "break beta's plugin (syntax error in main.lua)"
  echo 'this is not lua (' >"$HOME/.vfox/plugin/beta/main.lua"
  show vfox doctor
  show vfox doctor --json
  show vfox list
  show vfox current
  envpath

  section "only when beta is named is the reason shown"
  showq vfox doctor beta
  showq vfox current beta
}

# colours stripped, so the transcript reads the same everywhere
esc=$(printf '\033')
main 2>&1 | sed -e "s/${esc}\[[0-9;]*m//g"
