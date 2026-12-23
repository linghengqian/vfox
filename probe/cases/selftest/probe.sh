#!/usr/bin/env bash
# Selftest of probe-lib.sh: a plain install / use / activate / exec round trip. It must print the same thing
# on every OS (except the line that says which one it is).
. "${PROBE_LIB:?run this through probe/run-probes.sh}"
newcase selftest
section "os: $PROBE_OS"
fakeplugin alpha
show vfox add --source "$CASE/alpha.lua"
show vfox install -y alpha@1.1.0
activate
show vfox use -p alpha@1.1.0
prompt
cat .vfox.toml
show vfox current alpha
show vfox list alpha
section "run the SDK's tool through PATH"
if [ "$PROBE_OS" = windows ]; then
  show cmd //c "alphatool.cmd"
else
  show alphatool
fi
section "exec"
if [ "$PROBE_OS" = windows ]; then
  show vfox exec alpha@1.1.0 -- cmd //c "alphatool.cmd"
else
  show vfox exec alpha@1.1.0 -- alphatool
fi
section "doctor"
show vfox doctor
