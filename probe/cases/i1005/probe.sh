#!/usr/bin/env bash
# probe for version-fox/vfox#1005: vfox config <key> for a key that does not exist prints nothing and exits 0
. "${PROBE_LIB:?run this through probe/run-probes.sh}"
newcase config-read-unknown-key

# streams CMD...: like show, but says what went to stdout and what to stderr
# (a plain transcript loses which of the two a line came from).
streams() {
  echo "\$ $*"
  "$@" >"$PROBE_TMP/out" 2>"$PROBE_TMP/err"
  local rc=$?
  echo "[exit $rc]"
  echo "stdout bytes: $(wc -c <"$PROBE_TMP/out" | tr -d ' ')"
  sed 's/^/  | /' "$PROBE_TMP/out"
  if [ -s "$PROBE_TMP/err" ]; then echo "stderr: not empty"; else echo "stderr: empty"; fi
  sed 's/^/  | /' "$PROBE_TMP/err"
  return 0
}

section "a key that exists"
show vfox config proxy.enable

section "reading a misspelled key and keys that never existed: no output, exit 0"
show vfox config proxy.enabel
show vfox config nosuch
show vfox config proxy.url.extra

section "writing and unsetting the same keys: an error, exit 1"
show vfox config proxy.enabel true
show vfox config --unset proxy.enabel

section "which stream carries what (an empty setting prints one newline, an unknown key nothing)"
streams vfox config proxy.url
streams vfox config proxy.enabel
streams vfox config proxy.enabel true

section "a script that reads the misspelled key, with proxy.enable set to true"
show vfox config proxy.enable true
show vfox config proxy.enable
echo '$ [ "$(vfox config proxy.enabel)" = true ] && echo "proxy on" || echo "proxy off"'
[ "$(vfox config proxy.enabel)" = true ] && echo "proxy on" || echo "proxy off"
echo '$ [ "$(vfox config proxy.enable)" = true ] && echo "proxy on" || echo "proxy off"'
[ "$(vfox config proxy.enable)" = true ] && echo "proxy on" || echo "proxy off"

section "the aliases table, edited into config.yaml as the docs describe"
printf 'aliases:\n  nodejs:\n    lts: 20.0.0\n' >>"$HOME/.vfox/config.yaml"
show vfox config aliases.nodejs.lts
show vfox config aliases.nodejs.nope
show vfox config aliases.java
show vfox config aliases.nodejs.lts.x
show vfox config gitignore.enable.x
show vfox config gitignore.nope
