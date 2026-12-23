#!/usr/bin/env bash
# probe for version-fox/vfox#1052: an error in a plugin's ParseLegacyFile hook is dropped silently, doctor says "No problems found."
. "${PROBE_LIB:?run this through probe/run-probes.sh}"

# envpath: `vfox env -s bash`, printing only the PATH entries of vfox's own links (the rest of PATH differs on every machine)
envpath() {
  echo '$ vfox env -s bash   # only the PATH entries below .vfox/sdks are printed'
  vfox env -s bash >"$PROBE_TMP/env.txt" 2>&1
  local rc=$?
  tr ':' '\n' <"$PROBE_TMP/env.txt" | sed -n -e 's|^export PATH="||' -e 's|^.*/\.vfox/sdks/|.vfox/sdks/|p'
  echo "[exit $rc]"
}

main() {
  newcase legacy-parse-failure

  # The test plugin of the issue (alpha.lua), line for line. One portability change: PostInstall also
  # works on Windows (a .cmd file instead of a shell script), and it keeps its eight lines, so that the
  # error still says main.lua:19 as in the issue.
  cat >alpha.lua <<'LUA'
PLUGIN = {name="alpha", version="0.0.1", description="demo", author="demo", minRuntimeVersion="0.0.0",
          legacyFilenames = {".alpha-version"}}
function PLUGIN:Available(ctx) return {{version="1.0.0"}, {version="1.1.0"}} end
function PLUGIN:PreInstall(ctx) return {version=ctx.version} end
function PLUGIN:PostInstall(ctx)
  local bin, win = ctx.sdkInfo["alpha"].path .. "/bin", RUNTIME.osType == "windows"
  os.execute(win and ('mkdir "' .. bin:gsub("/", "\\") .. '" >nul 2>&1') or ("mkdir -p '" .. bin .. "'"))
  local f = assert(io.open(bin .. (win and "/alphatool.cmd" or "/alphatool"), "wb"))
  f:write(win and "@echo off\r\necho alphatool\r\n" or "#!/bin/sh\necho alphatool\n")
  f:close()
  if not win then os.execute("chmod +x '" .. bin .. "/alphatool'") end
end
function PLUGIN:EnvKeys(ctx) return {{key="PATH", value=ctx.path .. "/bin"}} end
function PLUGIN:ParseLegacyFile(ctx)
  local f = io.open(ctx.filepath, "r")
  local text = f:read("*a")
  f:close()
  local major = text:match("^(%d+)")      -- "1.1.0" -> "1";  "lts/*" -> nil
  return {version = major .. ".1.0"}      -- raises for "lts/*": attempt to concatenate a nil value
end
LUA

  # a shell where `vfox activate` is set up (without it doctor reports path.not-activated)
  activate

  section "setup"
  show vfox add --source ./alpha.lua
  show vfox install -y alpha@1.1.0

  section "a file the plugin can read"
  printf '1.1.0\n' >.alpha-version
  show vfox current alpha
  envpath

  section "a file the plugin cannot read (it raises)"
  printf 'lts/*\n' >.alpha-version
  show vfox current alpha
  envpath
  show vfox exec alpha -- alphatool
  show vfox doctor alpha
  show vfox doctor --json alpha
  echo '$ vfox --debug current alpha 2>&1 | grep -i "legacy file failed"'
  vfox --debug current alpha 2>&1 | grep -i "legacy file failed"
}

main
