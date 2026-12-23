#!/usr/bin/env bash
# probe for version-fox/vfox#1011: a plugin directory that is a Windows junction (mklink /J)
# platforms: windows
. "${PROBE_LIB:?run this through probe/run-probes.sh}"
newcase hw1
fakeplugin alpha
show vfox add --source "$CASE/alpha.lua"
show vfox install -y alpha@1.0.0
section "plugin directory is a real directory"
show vfox list
show vfox current
show vfox doctor
section "moved elsewhere, replaced by a junction to it"
plug=$HOME/.vfox/plugin
mv "$plug/alpha" "$CASE/alpha-real"
cmd //c "mklink /J $(cygpath -w "$plug/alpha") $(cygpath -w "$CASE/alpha-real")"
cmd //c "dir /AL $(cygpath -w "$plug")" | sed 's/^.*<JUNCTION>/<JUNCTION>/' | grep JUNCTION
show vfox list
show vfox current
show vfox doctor
section "the same through a directory symlink (needs the privilege; Git Bash falls back to a copy without it)"
rm -rf "$plug/alpha"
MSYS=winsymlinks:nativestrict ln -s "$CASE/alpha-real" "$plug/alpha" 2>&1
cmd //c "dir /AL $(cygpath -w "$plug")" | grep -E 'SYMLINK|JUNCTION' | sed 's/^.*<\(SYMLINKD\|JUNCTION\)>/<\1>/'
show vfox list
section "commands that name the SDK"
show vfox current alpha
show vfox list alpha
