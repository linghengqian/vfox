#!/usr/bin/env bash
# probe for version-fox/vfox#1098: a [tools] table whose version is not a string is read as the version "unknown"
. "${PROBE_LIB:?run this through probe/run-probes.sh}"

# The demo plugin of the issue. PostInstall is the issue's own on Linux and macOS; on Windows cmd.exe has no
# mkdir -p, touch or chmod, so there it makes the directory and the file with Lua (a portability change only).
write_plugin() {
  if [ "$PROBE_OS" = windows ]; then
    cat >alpha.lua <<'LUA'
PLUGIN = {name = "alpha", version = "0.0.1", description = "demo", author = "demo", minRuntimeVersion = "0.0.0"}
function PLUGIN:Available(ctx) return {{version = "21"}, {version = "17"}} end
function PLUGIN:PreInstall(ctx)
    if ctx.version ~= "21" and ctx.version ~= "17" then error("alpha has no version " .. ctx.version) end
    return {version = ctx.version}
end
function PLUGIN:PostInstall(ctx)
    local bin = ctx.sdkInfo["alpha"].path .. "/bin"
    os.execute('mkdir "' .. bin:gsub("/", "\\") .. '" >nul 2>&1')
    local f = assert(io.open(bin .. "/alpha.cmd", "wb"))
    f:write("@echo off\r\n")
    f:close()
end
function PLUGIN:EnvKeys(ctx) return {{key = "PATH", value = ctx.path .. "/bin"}} end
LUA
  else
    cat >alpha.lua <<'LUA'
PLUGIN = {name = "alpha", version = "0.0.1", description = "demo", author = "demo", minRuntimeVersion = "0.0.0"}
function PLUGIN:Available(ctx) return {{version = "21"}, {version = "17"}} end
function PLUGIN:PreInstall(ctx)
    if ctx.version ~= "21" and ctx.version ~= "17" then error("alpha has no version " .. ctx.version) end
    return {version = ctx.version}
end
function PLUGIN:PostInstall(ctx)
    local bin = ctx.sdkInfo["alpha"].path .. "/bin"
    os.execute("mkdir -p '" .. bin .. "' && touch '" .. bin .. "/alpha' && chmod +x '" .. bin .. "/alpha'")
end
function PLUGIN:EnvKeys(ctx) return {{key = "PATH", value = ctx.path .. "/bin"}} end
LUA
  fi
}

# Like show, for `vfox install --all` and `vfox env`. The progress line of install redraws itself with carriage
# returns, and the number of frames and the seconds in them vary, so the progress lines and the blank line before
# them are left out. env ends its output without a newline, so one is added to keep "[exit N]" on its own line.
show_tidy() {
  echo "\$ $*"
  "$@" >"$PROBE_TMP/tidy.out" 2>&1
  local rc=$?
  tr '\r' '\n' <"$PROBE_TMP/tidy.out" | grep -v -e 'installing\.\.\.' -e 'Installation completed' -e '^$' | awk 1
  echo "[exit $rc]"
}

# try NAME LABEL TOOLSLINE: the steps of "To reproduce" in a fresh HOME, with the given line under [tools].
try() {
  newcase "$1"
  section ".vfox.toml:  $3      ($2)"
  write_plugin
  vfox add --source ./alpha.lua >/dev/null 2>&1 || echo "vfox add failed"
  activate
  printf '[tools]\n%s\n' "$3" >.vfox.toml
  show vfox current alpha
  show_tidy vfox env -s bash
  show_tidy vfox install --all -y
  show vfox doctor
}

newcase probe-1098
echo "# the progress line of 'vfox install --all' is left out of this transcript"
try plain-int "an integer in the plain form" 'alpha = 21'
try table-string "a string, for comparison" 'alpha = { version = "21", vendor = "demo" }'
try table-int "an integer" 'alpha = { version = 21, vendor = "demo" }'
try table-float "a float" 'alpha = { version = 1.10 }'
try table-empty "an empty string" 'alpha = { version = "", vendor = "demo" }'
