#!/usr/bin/env bash
# probe for version-fox/vfox#1041: exec and install do not know the reserved version `system`
# The plugin alpha comes from fakeplugin: its Available, PreInstall and EnvKeys are those of the
# issue's alpha.lua, and its PostInstall also works on Windows.
# The sections up to "the explicit forms" are the commands of the issue's "To reproduce"; the two
# "extra" sections at the end show the other ways to reach the same two faults.
. "${PROBE_LIB:?run this through probe/run-probes.sh}"
newcase issue1041

# The transcript must not hold the temporary home or colour codes.
H=$HOME
ESC=$(printf '\033')
scrub() {
  if [ "$PROBE_OS" = windows ]; then
    sed -e "s|${ESC}\[[0-9;]*m||g" -e 's|\\|/|g' -e 's|[A-Za-z]:/[^ ]*/home/|~/|g' -e "s|$H|~|g"
  else
    sed -e "s|${ESC}\[[0-9;]*m||g" -e "s|/private$H|~|g" -e "s|$H|~|g"
  fi
}

{
  fakeplugin alpha
  mv "$CASE/alpha.lua" ./alpha.lua

  section "setup: add the plugin and install 1.0.0"
  show vfox add --source ./alpha.lua
  show vfox install -y alpha@1.0.0
  export __VFOX_SHELL=bash # what `vfox activate bash` sets

  section "a project that selects system"
  show vfox use -p alpha@system
  show cat .vfox.toml
  show vfox current alpha
  echo '$ vfox env -s bash | tr ";" "\n" | grep -c alpha    # lines that mention alpha: none, as documented'
  vfox env -s bash | tr ';' '\n' | grep -c alpha
  show vfox doctor

  section "exec without a version, system from .vfox.toml"
  show vfox exec alpha -- echo hi

  section "exec without a version, system from .tool-versions"
  rm .vfox.toml
  printf 'alpha system\n' >.tool-versions
  show vfox exec alpha -- echo hi
  rm -f .tool-versions .vfox.toml

  section "the explicit forms"
  show vfox exec alpha@system -- echo hi
  show ls ~/.vfox/cache/alpha
  show vfox uninstall alpha@system
  show vfox install -y alpha@system
  show ls ~/.vfox/cache/alpha

  section "extra: install without a version, in a project that selects system"
  show vfox uninstall alpha@system
  show vfox use -p alpha@system
  show vfox install -y alpha
  show ls ~/.vfox/cache/alpha
  rm -f .vfox.toml

  section "extra: a legacy version file that holds system"
  fakeplugin beta 1.0.0
  cat >>"$CASE/beta.lua" <<'LUA'
PLUGIN.legacyFilenames = {".betarc"}
function PLUGIN:ParseLegacyFile(ctx)
  local f = assert(io.open(ctx.filepath, "r"))
  local s = f:read("*a")
  f:close()
  return {version = (s:gsub("%s+$", ""))}
end
LUA
  vfox add --source "$CASE/beta.lua" >/dev/null 2>&1
  vfox install -y beta@1.0.0 >/dev/null 2>&1
  printf 'system\n' >.betarc
  show vfox current beta
  show vfox exec beta -- echo hi
  rm -f .betarc
} 2>&1 | scrub
