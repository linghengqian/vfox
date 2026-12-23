#!/usr/bin/env bash
# probe for version-fox/vfox#1054: link --detect lists candidates that link then refuses
. "${PROBE_LIB:?run this through probe/run-probes.sh}"
# One stream: stdout and stderr keep the order in which vfox wrote them (docker run delivers them separately).
exec 2>&1

# The demo plugin of the issue (alpha.lua), written out as the issue shows it.
write_alpha() {
  cat >alpha.lua <<'LUA'
PLUGIN = {name="alpha", version="0.0.1", description="demo", author="demo", minRuntimeVersion="0.0.0"}
function PLUGIN:Available(ctx) return {{version="1.0.0"}} end
function PLUGIN:PreInstall(ctx) return {version=ctx.version} end
function PLUGIN:EnvKeys(ctx) return {{key="PATH", value=ctx.path .. "/bin"}} end
-- three installations that other tools put on the machine (the root is given by ALPHA_EXT)
function PLUGIN:Detect(ctx)
  local base = os.getenv("ALPHA_EXT")
  return {
    {version = "1.1.0-good",  path = base .. "/good",  note = "launcher with the execute bit"},
    {version = "1.2.0-bad",   path = base .. "/bad",   note = "launcher without the execute bit"},
    {version = "1.3.0-empty", path = base .. "/empty", note = "bin directory without a command"},
  }
end
LUA
}

# The same plugin with one change, for the two extra cases of the issue ("Detect returns ...  -> ~/ext/new"):
# Detect returns the names in ALPHA_NAMES (separated by ;), each one pointing to $ALPHA_EXT/new, note "found".
write_alpha_names() {
  cat >alpha.lua <<'LUA'
PLUGIN = {name="alpha", version="0.0.1", description="demo", author="demo", minRuntimeVersion="0.0.0"}
function PLUGIN:Available(ctx) return {{version="1.0.0"}} end
function PLUGIN:PreInstall(ctx) return {version=ctx.version} end
function PLUGIN:EnvKeys(ctx) return {{key="PATH", value=ctx.path .. "/bin"}} end
function PLUGIN:Detect(ctx)
  local base = os.getenv("ALPHA_EXT")
  local found = {}
  for name in string.gmatch(os.getenv("ALPHA_NAMES") or "", "[^;]+") do
    found[#found + 1] = {version = name, path = base .. "/new", note = "found"}
  end
  return found
end
LUA
}

# launcher DIR EXECUTABLE(yes|no): DIR/bin/alphatool. On Linux and macOS the execute bit decides; on Windows the
# extension does (PATHEXT), so a launcher that is not one is a .txt file there.
launcher() {
  mkdir -p "$1/bin"
  if [ "$PROBE_OS" = windows ]; then
    if [ "$2" = yes ]; then
      printf '@echo off\r\necho %s\r\n' "$(basename "$1")" >"$1/bin/alphatool.cmd"
    else
      printf '@echo off\r\necho %s\r\n' "$(basename "$1")" >"$1/bin/alphatool.txt"
    fi
  else
    printf '#!/bin/sh\necho %s\n' "$(basename "$1")" >"$1/bin/alphatool"
    if [ "$2" = yes ]; then chmod +x "$1/bin/alphatool"; else chmod -x "$1/bin/alphatool"; fi
  fi
}

##############################################################################
newcase main
write_alpha
export ALPHA_EXT=$HOME/ext
mkdir -p "$ALPHA_EXT/empty/bin"
launcher "$ALPHA_EXT/good" yes
launcher "$ALPHA_EXT/bad" no

section "to reproduce: three installations, one good, one without the execute bit, one with an empty bin"
show vfox add --source ./alpha.lua
show vfox link --detect --yes alpha
show vfox list alpha
show vfox link alpha@manual-bad "$ALPHA_EXT/bad"

##############################################################################
# Without --yes: a script has no terminal, so the command lists and then asks for -y. The list is the same.
newcase noyes
write_alpha
export ALPHA_EXT=$HOME/ext
mkdir -p "$ALPHA_EXT/empty/bin"
launcher "$ALPHA_EXT/good" yes
launcher "$ALPHA_EXT/bad" no

section "without --yes (no terminal here): the same list, then the demand for -y"
show vfox add --source ./alpha.lua
# stdin from /dev/null and stdout into a pipe: the command can never wait for an answer, even in a terminal
echo '$ vfox link --detect alpha'
vfox link --detect alpha </dev/null 2>&1 | cat
echo "[exit ${PIPESTATUS[0]}]"
show vfox list alpha

##############################################################################
newcase twoMore
write_alpha_names
export ALPHA_EXT=$HOME/ext
launcher "$ALPHA_EXT/old" yes
launcher "$ALPHA_EXT/new" yes

section "two more cases: a name that was linked and whose directory is gone"
show vfox add --source ./alpha.lua
show vfox link alpha@2.0.0 "$ALPHA_EXT/old"
rm -rf "$ALPHA_EXT/old"
show vfox list alpha
export ALPHA_NAMES=2.0.0
show vfox link --detect --yes alpha

section "two more cases: names that link cannot use"
export ALPHA_NAMES='system;latest;has space'
show vfox link --detect --yes alpha
echo '$ vfox --debug link --detect --yes alpha 2>&1 | grep -i "unusable"'
vfox --debug link --detect --yes alpha 2>&1 | grep -i "unusable"
echo "[exit ${PIPESTATUS[0]}]"
