#!/usr/bin/env bash
# probe for version-fox/vfox#1006: uninstall and reinstall of a version that holds read-only files and directories
# (what `go mod download` leaves in a GOPATH below the version directory). On Windows the nearest thing to
# `chmod -R a-w` is the read-only attribute (`attrib +R`).
# platforms: windows
. "${PROBE_LIB:?run this through probe/run-probes.sh}"
newcase hw3
fakeplugin alpha
show vfox add --source "$CASE/alpha.lua"
show vfox install -y alpha@1.0.0
show vfox install -y alpha@2.0.0
for v in 1.0.0 2.0.0; do
  RT=$HOME/.vfox/cache/alpha/v-$v/alpha-$v
  mkdir -p "$RT/packages/pkg/mod/example.com/dep@v1.0.0"
  echo 'package dep' >"$RT/packages/pkg/mod/example.com/dep@v1.0.0/dep.go"
  cmd //c "attrib +R $(cygpath -w "$RT/packages/pkg/mod")\\* /S /D" >/dev/null
  cmd //c "attrib +R $(cygpath -w "$RT/packages/pkg/mod/example.com/dep@v1.0.0/dep.go")" >/dev/null
done
section "attributes of the file"
cmd //c "attrib $(cygpath -w "$HOME/.vfox/cache/alpha/v-1.0.0/alpha-1.0.0/packages/pkg/mod/example.com/dep@v1.0.0/dep.go")"
section "(a) uninstall"
show vfox uninstall alpha@1.0.0
show vfox uninstall alpha@1.0.0
section "what is left in the install root"
ls -A "$HOME/.vfox/cache/alpha"
section "(b) reinstall"
show vfox install -y --reinstall alpha@2.0.0
show vfox list alpha
