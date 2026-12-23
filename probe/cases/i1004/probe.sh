#!/usr/bin/env bash
# probe for version-fox/vfox#1004: `vfox add` without a plugin name asks the registry for <registry>/.json
. "${PROBE_LIB:?run this through probe/run-probes.sh}"
newcase add-without-name

# showq LABEL CMD...: like show, but prints LABEL as the command line (show drops the quotes of an empty argument).
showq() {
  echo "\$ $1"
  shift
  "$@"
  echo "[exit $?]"
}

# reqlog: the requests the local registry has received so far (nothing when it is not running).
SRV_PID=
reqlog() {
  if [ -n "$SRV_PID" ]; then
    echo "--- requests the registry has received so far:"
    cat "$CASE/requests.log"
  fi
}

section "1. the issue's To reproduce: a registry address where nothing listens"
mkdir -p ~/.vfox && printf 'registry:\n  address: http://127.0.0.1:9\n' > ~/.vfox/config.yaml   # nothing listens there
show vfox add
show vfox add --alias foo
showq "vfox add ''" vfox add ''

section "2. what the registry is asked: a registry on 127.0.0.1 that answers 404 and logs each request"
if [ -z "${PROBE_SRV:-}" ] || [ ! -x "$PROBE_SRV" ]; then
  echo "skipped: PROBE_SRV is not set (the runner builds srv.go and sets it)"
else
  "$PROBE_SRV" -portfile "$CASE/port" -log "$CASE/requests.log" -ttl 45s &
  SRV_PID=$!
  disown "$SRV_PID" 2>/dev/null
  i=0
  while [ ! -s "$CASE/port" ] && [ "$i" -lt 50 ]; do
    sleep 0.2 2>/dev/null || sleep 1
    i=$((i + 1))
  done
  if [ ! -s "$CASE/port" ]; then
    echo "skipped: the local registry did not start"
    kill "$SRV_PID" 2>/dev/null
    SRV_PID=
  else
    PORT=$(cat "$CASE/port")
    printf 'registry:\n  address: http://127.0.0.1:%s\n' "$PORT" > ~/.vfox/config.yaml
    show vfox add
    show vfox add --alias foo
    showq "vfox add ''" vfox add ''
    reqlog
  fi
fi

section "3. commands that need a name answer at once, without a request"
show vfox use
show vfox unuse
show vfox info
show vfox remove
reqlog

section "4. control: --source without a name is valid, the plugin's own name is used"
fakeplugin alpha
show vfox add --source ../alpha.lua
reqlog

if [ -n "$SRV_PID" ]; then
  kill "$SRV_PID" 2>/dev/null
fi
