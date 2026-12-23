#!/usr/bin/env bash
# probe for version-fox/vfox#1034: `vfox cd` without an SDK opens ~/.vfox, not VFOX_HOME
. "${PROBE_LIB:?run this through probe/run-probes.sh}"
newcase cd

# `vfox cd` starts a new copy of the shell that started it, in the directory it picked. The new shell reads its
# commands from the pipe, prints the directory it started in and exits.

section "VFOX_HOME unset: vfox cd"
echo 'echo "shell started in: $PWD"; exit' | show vfox cd

# The issue uses /opt/vfox; the probe may only write below its scratch directory. The directory has to exist:
# vfox config -l creates plugin/ and cache/ in an existing VFOX_HOME, and nothing otherwise.
export VFOX_HOME=$CASE/shared
mkdir -p "$VFOX_HOME"
if [ "$PROBE_OS" = windows ]; then
  VFOX_HOME=$(cygpath -m "$VFOX_HOME")
  export VFOX_HOME
fi

section "VFOX_HOME=$VFOX_HOME"
echo '$ vfox config -l >/dev/null'
vfox config -l >/dev/null
echo "[exit $?]"
show ls "$VFOX_HOME"
echo 'echo "shell started in: $PWD"; exit' | show vfox cd

section "same VFOX_HOME: vfox cd --plugin without an SDK name"
echo 'echo "shell started in: $PWD"; exit' | show vfox cd --plugin
