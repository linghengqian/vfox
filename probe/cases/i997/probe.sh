#!/usr/bin/env bash
# probe for version-fox/vfox#997: surplus arguments are silently ignored (use, unuse, uninstall, remove, info, current, list, doctor, install --all)
. "${PROBE_LIB:?run this through probe/run-probes.sh}"

# One stream, so that the order of the lines in the transcript is fixed.
exec 2>&1

# The transcript has no colours, no carriage returns, no trailing blanks and no temporary directory.
ESC=$(printf '\033')
clean() {
  tr -d '\r' | sed -e "s/${ESC}\[[0-9;]*[A-Za-z]//g" -e 's/[[:space:]]*$//' \
    -e 's|^Removing .* plugin\.\.\.$|Removing <plugin directory> plugin...|' \
    -e 's|^Removing .* sdk\.\.\.$|Removing <sdk directory> sdk...|'
}
run() { show "$@" 2>&1 | clean; }

# catg: the global version file (the issue prints it with cat ~/.vfox/.vfox.toml)
catg() {
  echo '$ cat ~/.vfox/.vfox.toml'
  if [ -f "$HOME/.vfox/.vfox.toml" ]; then clean <"$HOME/.vfox/.vfox.toml"; else echo "(no file)"; fi
}
# pin: the project pins alpha 1.0.0
pin() {
  echo '# the project directory gets a .vfox.toml with: [tools] alpha = "1.0.0"'
  printf '[tools]\nalpha = "1.0.0"\n' >.vfox.toml
}

# The setup of the issue: alpha has 1.0.0, 1.1.0 and 2.0.0, beta has 1.0.0 and 2.0.0 available,
# and alpha@1.0.0 alpha@1.1.0 alpha@2.0.0 beta@1.0.0 are installed.
newcase surplus
if [ "$PROBE_OS" = windows ]; then
  # the issue's PostInstall shells out to mkdir -p and chmod; probe-lib has an equivalent plugin for Windows
  fakeplugin alpha 1.0.0 1.1.0 2.0.0
  fakeplugin beta 1.0.0 2.0.0
else
  cat >"$CASE/alpha.lua" <<'LUA'
PLUGIN = {name="alpha", version="0.0.1", description="demo", author="demo", minRuntimeVersion="0.0.0"}
function PLUGIN:Available(ctx) return {{version="1.0.0"}, {version="1.1.0"}, {version="2.0.0"}} end
function PLUGIN:PreInstall(ctx) return {version=ctx.version} end
function PLUGIN:PostInstall(ctx)
  local bin = ctx.sdkInfo["alpha"].path .. "/bin"
  os.execute("mkdir -p '" .. bin .. "'")
  local f = assert(io.open(bin .. "/alphatool", "w"))
  f:write("#!/bin/sh\necho alphatool " .. ctx.sdkInfo["alpha"].version .. "\n")
  f:close()
  os.execute("chmod +x '" .. bin .. "/alphatool'")
end
function PLUGIN:EnvKeys(ctx) return {{key="PATH", value=ctx.path .. "/bin"}} end
LUA
  # beta.lua is the same with alpha replaced by beta and the versions 1.0.0 and 2.0.0
  sed -e 's/alpha/beta/g' -e 's/{version="1.1.0"}, //' "$CASE/alpha.lua" >"$CASE/beta.lua"
fi
vfox add --source "$CASE/alpha.lua" >/dev/null 2>&1
vfox add --source "$CASE/beta.lua" >/dev/null 2>&1
vfox install -y alpha@1.0.0 alpha@1.1.0 alpha@2.0.0 beta@1.0.0 >/dev/null 2>&1
cp -R "$HOME/.vfox" "$CASE/pristine"
activate

# fresh: the state the setup left (every group below starts from it; no project file)
fresh() {
  cd "$CASE/proj" || exit 1
  rm -rf "$HOME/.vfox" .vfox.toml
  cp -R "$CASE/pristine" "$HOME/.vfox"
}

section "setup"
run vfox --version
run vfox list alpha
run vfox list beta

section "use -g alpha@1.0.0 beta@1.0.0"
fresh
run vfox use -g alpha@1.0.0 beta@1.0.0
catg

section "use -g alpha 2.0.0 (a space where @ belongs; the project pins alpha 1.0.0)"
fresh
pin
run vfox use -g alpha 2.0.0
catg

section "uninstall alpha@1.1.0 alpha@2.0.0"
fresh
run vfox uninstall alpha@1.1.0 alpha@2.0.0
run vfox list alpha

section "unuse -g alpha beta (both are in the global file)"
fresh
vfox use -g alpha@1.0.0 >/dev/null 2>&1
vfox use -g beta@1.0.0 >/dev/null 2>&1
catg
run vfox unuse -g alpha beta
catg

section "remove -y alpha beta"
fresh
run vfox remove -y alpha beta
echo '$ ls ~/.vfox/plugin'
ls "$HOME/.vfox/plugin"

section "install -y --all beta@2.0.0 (the project pins alpha 1.0.0)"
fresh
pin
run vfox install -y --all beta@2.0.0
run vfox list beta

section "doctor alpha beta nosuchsdk"
fresh
run vfox doctor alpha beta nosuchsdk
echo "# for contrast: the same SDK name as the first argument is refused"
run vfox doctor nosuchsdk

section "current, list and info with a second SDK (both are in use)"
fresh
vfox use -g alpha@2.0.0 >/dev/null 2>&1
vfox use -g beta@1.0.0 >/dev/null 2>&1
run vfox current alpha beta
run vfox list alpha beta
run vfox info alpha beta

section "for comparison: commands that count their arguments"
fresh
run vfox include-path alpha beta
run vfox link a@1 /x extra
