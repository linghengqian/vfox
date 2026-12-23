#!/usr/bin/env bash
# probe for version-fox/vfox#999: vfox exec prints a stray "exit status N" line and exits 255 for a signalled command
. "${PROBE_LIB:?run this through probe/run-probes.sh}"
newcase exec-exit-status
# one stream, so that the order of stdout and stderr in the transcript is fixed
exec 2>&1

section "setup: a fake SDK alpha@1.1.0 (any installed SDK works)"
fakeplugin alpha
vfox add --source "$CASE/alpha.lua" >/dev/null 2>&1 && echo "plugin alpha added"
vfox install -y alpha@1.1.0 >/dev/null 2>&1 && echo "alpha@1.1.0 installed"

section "a command that fails: stderr gets a second line, 'exit status 1'"
show vfox exec alpha@1.1.0 -- sh -c 'echo "FAIL: 1 test failed" >&2; exit 1'

section "a command that exits with 42: the status is right, the extra line is there"
show vfox exec alpha@1.1.0 -- sh -c 'exit 42'

if [ "$PROBE_OS" = windows ]; then
  section "killed by a signal: not applicable on Windows"
  echo "skipped: a Windows process has no signal exit status"
else
  section "killed by SIGTERM: sh says 143"
  show vfox exec alpha@1.1.0 -- sh -c 'kill -TERM $$'

  section "killed by SIGKILL: sh says 137"
  show vfox exec alpha@1.1.0 -- sh -c 'kill -KILL $$'

  # bash prints its own "Killed" or "Terminated" notice (with a process id) for a signalled child: hide it
  section "for comparison, without vfox"
  show sh -c 'kill -KILL $$' 2>/dev/null
  show sh -c 'kill -TERM $$' 2>/dev/null
  if command -v timeout >/dev/null 2>&1; then
    show timeout 5 sh -c 'kill -TERM $$' 2>/dev/null
  else
    echo "(no timeout command on this machine)"
  fi
fi

section "the extra line is on stderr, not on stdout"
vfox exec alpha@1.1.0 -- sh -c 'echo "out"; echo "err" >&2; exit 1' >"$CASE/stdout.txt" 2>"$CASE/stderr.txt"
echo "[exit $?]"
echo "stdout:"
cat "$CASE/stdout.txt"
echo "stderr:"
cat "$CASE/stderr.txt"
