#!/usr/bin/env bash
# probe for version-fox/vfox#1080: the USAGE line of 11 commands has no arguments, and `vfox current` prints a sentence there
. "${PROBE_LIB:?run this through probe/run-probes.sh}"
newcase usage

# The USAGE line of one command, as in the issue: the line after "USAGE:".
usage_line() {
  vfox "$1" --help 2>&1 | awk '/^USAGE:/{getline; sub(/^ +/,""); print; exit}'
}

section 'vfox install --help'
show vfox install --help

section 'vfox current --help'
show vfox current --help

section 'USAGE line of the twelve commands that name no arguments'
for c in add cd config install list remove search uninstall unuse update use current; do
  printf '%-10s %s\n' "$c" "$(vfox $c --help 2>&1 | awk '/^USAGE:/{getline; sub(/^ +/,""); print; exit}')"
done

section 'USAGE line of the seven commands that do'
for c in exec doctor info link include-path lib-path migrate; do
  printf '%-12s %s\n' "$c" "$(vfox $c --help 2>&1 | awk '/^USAGE:/{getline; sub(/^ +/,""); print; exit}')"
done

section "vfox activate --help | sed -n '/^USAGE:/,/^\$/p'"
vfox activate --help | sed -n '/^USAGE:/,/^$/p'

section "vfox use --help | grep -e '--session'"
vfox use --help | grep -e '--session'

section 'Summary'
bare=0
names=""
for c in add cd config install list remove search uninstall unuse update use activate; do
  line=$(usage_line "$c")
  if [ "$line" = "vfox $c [options]" ]; then
    bare=$((bare + 1))
    names="$names $c"
  fi
done
echo "USAGE line is exactly 'vfox <command> [options]': $bare of 12 commands:$names"
line=$(usage_line current)
case "$line" in
  "vfox current"*) echo "current: the USAGE line starts with the command" ;;
  *) echo "current: the USAGE line is free text: $line" ;;
esac
