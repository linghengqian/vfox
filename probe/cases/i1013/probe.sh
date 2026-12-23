#!/usr/bin/env bash
# probe for version-fox/vfox#1013: a plugin whose Lua code fails to load cannot be updated, re-added, removed or unused
. "${PROBE_LIB:?run this through probe/run-probes.sh}"

# showq CMD...: like show, with stderr merged and the vfox home written as ~ (the temporary directory
# differs on every run and every OS)
showq() {
  echo "\$ $*"
  "$@" >"$PROBE_TMP/out.txt" 2>&1
  local rc=$?
  sed -e 's|[^[:space:]"]*[/\\]\.vfox[/\\]|~/.vfox/|g' "$PROBE_TMP/out.txt"
  echo "[exit $rc]"
  return 0
}

# quiet setup step: say something only when it fails
setup() {
  "$@" >"$PROBE_TMP/setup.txt" 2>&1 || {
    echo "setup failed: $*"
    cat "$PROBE_TMP/setup.txt"
  }
}

# the PATH entries that `vfox env -s bash` puts below ~/.vfox/sdks, one per line
envpath() {
  echo '$ vfox env -s bash   # only the PATH entries below ~/.vfox/sdks are printed'
  vfox env -s bash >"$PROBE_TMP/env.txt" 2>&1
  local rc=$?
  tr ':' '\n' <"$PROBE_TMP/env.txt" | sed -n -e 's|^export PATH="||' -e 's|^.*/\.vfox/sdks/|~/.vfox/sdks/|p'
  echo "export PATH lines: $(grep -c '^export PATH=' "$PROBE_TMP/env.txt")"
  echo "[exit $rc]"
}

# what the shell finds at the next prompt
tool() {
  prompt
  echo '$ command -v goodtool   # at the next prompt'
  if command -v goodtool >/dev/null 2>&1 || command -v goodtool.cmd >/dev/null 2>&1; then
    echo "found"
  else
    echo "not found"
  fi
}

# names in the two directories the issue talks about, and in the version file
tree() {
  echo '$ ls ~/.vfox/cache ~/.vfox/plugin'
  echo "cache:" $(ls "$HOME/.vfox/cache" 2>&1)
  echo "plugin:" $(ls "$HOME/.vfox/plugin" 2>&1)
}

# the demo plugin `good` of the issue, written out as the issue shows it; on Windows fakeplugin writes the
# same plugin without `mkdir -p` and `chmod`, which cmd.exe does not have. 1.0.0 is installed and selected
# globally; break_plugin then makes its Lua fail to load.
setup_broken() {
  newcase "$1"
  if [ "$PROBE_OS" = windows ]; then
    fakeplugin good 1.0.0 2.0.0
  else
    cat >"$CASE/good.lua" <<'LUA'
PLUGIN = {name="good", version="0.0.1", description="demo", author="demo", minRuntimeVersion="0.0.0"}
function PLUGIN:Available(ctx) return {{version="1.0.0"},{version="2.0.0"},} end
function PLUGIN:PreInstall(ctx) return {version=ctx.version} end
function PLUGIN:PostInstall(ctx)
  local bin = ctx.sdkInfo["good"].path .. "/bin"
  os.execute("mkdir -p '" .. bin .. "'")
  local f = assert(io.open(bin .. "/goodtool", "w"))
  f:write("#!/bin/sh\necho goodtool " .. ctx.sdkInfo["good"].version .. "\n")
  f:close()
  os.execute("chmod +x '" .. bin .. "/goodtool'")
end
function PLUGIN:EnvKeys(ctx) return {{key="PATH", value=ctx.path .. "/bin"}} end
LUA
  fi
  cp "$CASE/good.lua" ./good.lua
  activate
  setup vfox add --source ./good.lua
  setup vfox install -y good@1.0.0
  setup vfox use -g good@1.0.0
}

break_plugin() {
  echo 'error("this plugin cannot be loaded")' >>"$HOME/.vfox/plugin/good/main.lua"
}

main() {
  setup_broken broken-plugin

  section "healthy"
  envpath
  tool
  showq vfox list

  break_plugin
  section "the plugin no longer loads (#1012: list, current and doctor say nothing about it)"
  showq vfox list
  showq vfox current
  showq vfox doctor
  envpath
  tool

  section "every command that could repair it fails"
  showq vfox update good
  showq vfox update --all
  showq vfox add --source ./good.lua
  showq vfox remove -y good
  showq vfox unuse -g good
  showq vfox uninstall good@1.0.0

  section "still on disk"
  tree
  echo '$ cat ~/.vfox/.vfox.toml'
  cat "$HOME/.vfox/.vfox.toml"

  section "workaround 1: delete only the plugin directory and add the plugin again (the installed version is kept)"
  rm -rf "$HOME/.vfox/plugin/good"
  showq vfox add --source ./good.lua
  showq vfox list
  showq vfox current
  tool

  # the same state again, for the workaround the issue names
  setup_broken both-directories
  break_plugin
  section "workaround 2: delete ~/.vfox/plugin/good and ~/.vfox/cache/good (the installed version is gone)"
  rm -rf "$HOME/.vfox/plugin/good" "$HOME/.vfox/cache/good"
  tree
  showq vfox list
  showq vfox doctor
  echo '$ cat ~/.vfox/.vfox.toml'
  cat "$HOME/.vfox/.vfox.toml"
  echo '$ ls ~/.vfox/sdks'
  ls "$HOME/.vfox/sdks"
  showq vfox unuse -g good

  # the hook that `remove` runs, for a plugin that does load (the hook leaves a file in the working directory)
  section "remove does not run PreUninstall, uninstall does (a plugin that loads)"
  newcase hook
  fakeplugin hook 1.0.0 1.1.0
  cat >>"$CASE/hook.lua" <<'LUA'
function PLUGIN:PreUninstall(ctx)
  local f = io.open("preuninstall-ran", "w")
  f:write("ran\n")
  f:close()
end
LUA
  cp "$CASE/hook.lua" ./hook.lua
  activate
  setup vfox add --source ./hook.lua
  setup vfox install -y hook@1.0.0 hook@1.1.0
  setup vfox use -g hook@1.0.0
  setup vfox uninstall hook@1.1.0
  if [ -f ./preuninstall-ran ]; then echo "uninstall hook@1.1.0: PreUninstall ran"; else echo "uninstall hook@1.1.0: PreUninstall did not run"; fi
  rm -f ./preuninstall-ran
  setup vfox remove -y hook
  if [ -f ./preuninstall-ran ]; then echo "remove -y hook: PreUninstall ran"; else echo "remove -y hook: PreUninstall did not run"; fi
}

# colours stripped, so the transcript reads the same everywhere
esc=$(printf '\033')
main 2>&1 | sed -e "s/${esc}\[[0-9;]*m//g"
