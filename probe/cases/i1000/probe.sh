#!/usr/bin/env bash
# probe for version-fox/vfox#1000: vfox exec does not forward SIGTERM, SIGHUP or SIGINT to the command
# platforms: linux macos
. "${PROBE_LIB:?run this through probe/run-probes.sh}"

newcase signals
fakeplugin alpha 1.0.0 1.1.0 2.0.0
vfox add --source "$CASE/alpha.lua" >/dev/null 2>&1
vfox install -y alpha@1.1.0 >/dev/null 2>&1

# bash prints "line N: PID Hangup  command" when a background job dies from a signal that the shell does not
# trap. A no-op trap keeps that line out of the transcript; a trapped signal with a command is reset to its
# default in every command the shell starts, so vfox still gets the default action.
trap ':' HUP TERM

# wait_for FILE TEXT: wait up to 10 s until FILE contains TEXT.
wait_for() {
  local i=0
  while [ "$i" -lt 100 ]; do
    if grep -q "$2" "$1" 2>/dev/null; then return 0; fi
    sleep 0.1 2>/dev/null || sleep 1
    i=$((i + 1))
  done
  return 1
}
# say CMD...: print a command that the probe runs itself (in the background, so show cannot wrap it).
say() { printf '$ %s\n' "$*"; }
# log FILE: print a log with the process ids hidden.
log() { sed 's/pid=[0-9][0-9]*/pid=N/; s/^/    /' "$1"; }

section "vfox"
show vfox --version

section "app.sh, as in the issue: a command with a SIGTERM handler"
cat >app.sh <<'APP'
#!/bin/sh
echo "app: started pid=$$"
trap 'echo "app: got SIGTERM, shutting down gracefully"; exit 0' TERM
sleep 30 &
wait
APP
chmod +x app.sh
cat app.sh

section "kill -TERM to vfox exec (what docker stop sends to the main process)"
say 'vfox exec alpha@1.1.0 -- ./app.sh > app.log 2>&1 &'
vfox exec alpha@1.1.0 -- ./app.sh >app.log 2>&1 &
VPID=$!
wait_for app.log "app: started" || echo "the app did not start"
APID=$(sed -n 's/^app: started pid=//p' app.log)
say 'kill -TERM $!'
kill -TERM "$VPID"
wait "$VPID" 2>/dev/null
echo "vfox exit status: $?"
sleep 1
if kill -0 "$APID" 2>/dev/null; then echo "the command is STILL RUNNING"; else echo "the command is gone"; fi
echo "app.log:"
log app.log
# clean up: the orphaned command and the sleep it started (pkill is not everywhere; the sleep ends by itself)
if command -v pkill >/dev/null 2>&1; then pkill -KILL -P "$APID" 2>/dev/null; fi
kill -KILL "$APID" 2>/dev/null

section "control: the same app started by the shell gets the signal"
say './app.sh > control.log 2>&1 &'
./app.sh >control.log 2>&1 &
CPID=$!
wait_for control.log "app: started" || echo "the app did not start"
say 'kill -TERM $!'
kill -TERM "$CPID"
wait "$CPID" 2>/dev/null
echo "app exit status: $?"
echo "control.log:"
log control.log

# server.sh logs every signal it gets, and takes one second to clean up after SIGINT.
cat >server.sh <<'SRV'
#!/bin/sh
echo "$$" > server.pid
trap 'echo "server: got SIGTERM, shutting down"; exit 0' TERM
trap 'echo "server: got SIGHUP, shutting down"; exit 0' HUP
trap 'echo "server: got SIGINT, cleaning up (takes 1 s)"; sleep 1; echo "server: cleanup done"; exit 0' INT
echo "server: started"
while :; do sleep 0.2; done
SRV
chmod +x server.sh

for SIG in HUP TERM; do
  section "kill -$SIG to vfox exec, a command that handles it"
  rm -f server.pid server.log
  say 'vfox exec alpha@1.1.0 -- ./server.sh > server.log 2>&1 &'
  vfox exec alpha@1.1.0 -- ./server.sh >server.log 2>&1 &
  VPID=$!
  wait_for server.log "server: started" || echo "the server did not start"
  SPID=$(cat server.pid)
  say "kill -$SIG \$!"
  kill -"$SIG" "$VPID"
  wait "$VPID" 2>/dev/null
  echo "vfox exit status: $?"
  sleep 1
  if kill -0 "$SPID" 2>/dev/null; then echo "the command is STILL RUNNING"; else echo "the command is gone"; fi
  echo "server.log:"
  log server.log
  kill -KILL "$SPID" 2>/dev/null
done

section "Ctrl+C: SIGINT to the process group of vfox exec and the command, as the terminal sends it"
if command -v perl >/dev/null 2>&1; then
  rm -f server.pid server.log
  # perl starts a process group of its own, resets SIGINT (a background job of a script inherits "ignored"),
  # and becomes vfox, so $! is the process id of vfox and of the group.
  say 'perl -e '"'"'setpgrp(0,0); $SIG{INT}="DEFAULT"; exec @ARGV'"'"' vfox exec alpha@1.1.0 -- ./server.sh > server.log 2>&1 &'
  perl -e 'setpgrp(0,0); $SIG{INT}="DEFAULT"; exec @ARGV' vfox exec alpha@1.1.0 -- ./server.sh >server.log 2>&1 &
  GPID=$!
  wait_for server.log "server: started" || echo "the server did not start"
  SPID=$(cat server.pid)
  say 'kill -INT -- -$!'
  kill -INT -- "-$GPID"
  wait "$GPID" 2>/dev/null
  echo "vfox exit status: $? (this is the moment an interactive shell prints its prompt again)"
  if grep -q 'cleanup done' server.log; then echo "the command had finished by then: yes"; else echo "the command had finished by then: no"; fi
  wait_for server.log "cleanup done" || echo "the command never finished"
  echo "server.log:"
  log server.log
  kill -KILL "$SPID" 2>/dev/null
  kill -KILL -- "-$GPID" 2>/dev/null
else
  echo "perl not found: the Ctrl+C part is skipped"
fi
exit 0
