#!/usr/bin/env bash
# probe for version-fox/vfox#1011: a plugin directory that is a symlink (or junction) is skipped by list, current, update --all and doctor
. "${PROBE_LIB:?run this through probe/run-probes.sh}"
newcase symlinked-plugin

# say LABEL CMD...: like show, but prints LABEL as the command (the real one has a temporary path in it).
say() {
  local label=$1
  shift
  echo "\$ $label"
  "$@"
  local rc=$?
  echo "[exit $rc]"
}

# show_grep PATTERN CMD...: like show, but prints only the lines of the output that contain PATTERN.
show_grep() {
  local pat=$1
  shift
  echo "\$ $* | grep $pat"
  "$@" >"$CASE/grep.out" 2>&1
  local rc=$?
  grep "$pat" "$CASE/grep.out"
  echo "[exit $rc]"
}

fakeplugin alpha

section "setup: a registry nobody listens on (so update --all cannot reach a network), the plugin, one version, the activated shell"
show vfox config registry.address http://127.0.0.1:1
(cd "$CASE" && show vfox add --source ./alpha.lua)
show vfox install -y alpha@1.0.0
activate
show vfox use -p alpha@1.0.0
prompt

section "plugin directory is a real directory"
say 'ls ~/.vfox/plugin' ls "$HOME/.vfox/plugin"
show vfox list
show vfox current
show_grep Updating vfox update --all
show vfox doctor

section "move the plugin directory to ~/dev and link it back in"
echo '$ mkdir -p ~/dev && mv ~/.vfox/plugin/alpha ~/dev/alpha'
mkdir -p "$HOME/dev" && mv "$HOME/.vfox/plugin/alpha" "$HOME/dev/alpha"
if [ "$PROBE_OS" = windows ]; then
  echo '$ mklink /J %USERPROFILE%\.vfox\plugin\alpha %USERPROFILE%\dev\alpha'
  cmd //c mklink //J "$(cygpath -w "$HOME/.vfox/plugin/alpha")" "$(cygpath -w "$HOME/dev/alpha")" >/dev/null || echo "mklink failed"
else
  echo '$ ln -s ~/dev/alpha ~/.vfox/plugin/alpha'
  ln -s "$HOME/dev/alpha" "$HOME/.vfox/plugin/alpha" || echo "ln failed"
fi
say 'ls ~/.vfox/plugin/alpha' ls "$HOME/.vfox/plugin/alpha"

section "plugin directory is a link to that directory"
show vfox list
show vfox current
show_grep Updating vfox update --all
show vfox doctor

section "commands that name the SDK still work"
show vfox current alpha
show vfox list alpha
show vfox install -y alpha@1.0.0
show vfox use -p alpha@1.0.0

section "doctor does not look at the plugin: remove the SDK's command, then compare"
rm -f "$HOME"/.vfox/cache/alpha/v-1.0.0/alpha-1.0.0/bin/alphatool*
show vfox doctor
show_grep sdk.payload-empty vfox doctor alpha
