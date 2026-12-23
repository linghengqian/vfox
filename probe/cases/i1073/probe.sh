#!/usr/bin/env bash
# probe for version-fox/vfox#1073: the download bar is drawn when stderr is a file or a pipe, and ignores NO_COLOR
. "${PROBE_LIB:?run this through probe/run-probes.sh}"
newcase progress-bar

# The transcript has to be the same on every run, so sizes that depend on timing (the rate and the
# time left are part of every redraw) are printed as "at least 10^k".
mag() { # mag N
  local n=$1 p=1
  if [ "$n" -eq 0 ]; then
    echo 0
    return
  fi
  while [ $((p * 10)) -le "$n" ]; do p=$((p * 10)); done
  echo "at least $p"
}
nbytes() { echo $(($(wc -c <"$1"))); }
nlines() { echo $(($(wc -l <"$1"))); }
nesc() { echo $(($(tr -cd '\033' <"$1" | wc -c))); }
ncr() { echo $(($(tr -cd '\r' <"$1" | wc -c))); }
longest() { awk '{ if (length($0) > m) m = length($0) } END { print m + 0 }' "$1"; }
esc=$(printf '\033')

# report LABEL OUT ERR: what the two files received
report() {
  echo "--- $1"
  echo "    stdout: $(nlines "$2") lines, $(nesc "$2") ESC bytes, $(ncr "$2") CR"
  echo "    stderr: $(nlines "$3") LF, size $(mag "$(nbytes "$3")") bytes, $(mag "$(nesc "$3")") ESC bytes, $(mag "$(ncr "$3")") CR"
}

section "setup: archives of about 3 MB, 20 KB and 30 MB, served from 127.0.0.1"
mkdir -p "$CASE/pkg/alpha-1.0.0/bin" "$CASE/pkg/alpha-1.1.0/bin" "$CASE/pkg/alpha-2.0.0/bin" "$CASE/www"
for v in 1.0.0 1.1.0 2.0.0; do
  printf '#!/bin/sh\necho alphatool\n' >"$CASE/pkg/alpha-$v/bin/alphatool"
  chmod +x "$CASE/pkg/alpha-$v/bin/alphatool"
done
dd if=/dev/urandom of="$CASE/pkg/alpha-1.0.0/data.bin" bs=1000 count=3000 2>/dev/null
dd if=/dev/urandom of="$CASE/pkg/alpha-1.1.0/data.bin" bs=1000 count=20 2>/dev/null
dd if=/dev/urandom of="$CASE/pkg/alpha-2.0.0/data.bin" bs=1000 count=30000 2>/dev/null
for v in 1.0.0 1.1.0 2.0.0; do
  tar -czf "$CASE/www/alpha-$v.tar.gz" -C "$CASE/pkg" "alpha-$v"
done
echo "alpha-1.0.0.tar.gz is between 3000000 and 3100000 bytes: $(n=$(nbytes "$CASE/www/alpha-1.0.0.tar.gz"); if [ "$n" -ge 3000000 ] && [ "$n" -le 3100000 ]; then echo yes; else echo "no ($n)"; fi)"

cat >alpha.lua <<'EOF'
PLUGIN = {name="alpha", version="0.0.1", description="demo", author="demo", minRuntimeVersion="0.0.0"}
function PLUGIN:Available(ctx) return {{version="1.0.0"}} end
function PLUGIN:PreInstall(ctx)
  return {version=ctx.version, url=os.getenv("ALPHA_BASE") .. "/alpha-" .. ctx.version .. ".tar.gz"}
end
function PLUGIN:EnvKeys(ctx) return {{key="PATH", value=ctx.path .. "/bin"}} end
EOF

if [ -z "${PROBE_SRV:-}" ] || [ ! -x "$PROBE_SRV" ]; then
  echo "skipped: PROBE_SRV is not set (the runner builds srv.go and sets it)"
  exit 0
fi
"$PROBE_SRV" -dir "$CASE/www" -portfile "$CASE/port" -ttl 45s &
SRV_PID=$!
disown "$SRV_PID" 2>/dev/null
i=0
while [ ! -s "$CASE/port" ] && [ "$i" -lt 50 ]; do
  sleep 0.2 2>/dev/null || sleep 1
  i=$((i + 1))
done
if [ ! -s "$CASE/port" ]; then
  echo "skipped: the local file server did not start"
  kill "$SRV_PID" 2>/dev/null
  exit 0
fi
PORT=$(cat "$CASE/port")

section "To reproduce, run A: default environment, stdout and stderr in files"
show vfox add --source ./alpha.lua
export ALPHA_BASE=http://127.0.0.1:$PORT
echo '$ vfox install -y alpha@1.0.0 >out.log 2>err.log </dev/null'
vfox install -y alpha@1.0.0 >out.log 2>err.log </dev/null
echo "[exit $?]"
report "A. default environment" out.log err.log
A_BYTES=$(nbytes err.log)
A_ESC=$(nesc err.log)
A_CR=$(ncr err.log)
A_OUT_ESC=$(nesc out.log)
echo "--- out.log of run A (cat -v; the archive path is not printed)"
cat -v out.log | sed 's|^Unpacking .*|Unpacking <the downloaded archive>...|'
echo "--- the last redraw in err.log of run A (colour codes removed, rate and time replaced)"
tr '\r' '\n' <err.log | sed "s/${esc}\[[0-9;]*m//g" | grep -v '^ *$' | tail -n 1 | sed -e 's|([0-9.]* *[a-zA-Z]*/s)|(RATE)|' -e 's|\[[0-9]*s:[0-9]*s\]|[TIME]|'
REDRAWS=$(tr '\r' '\n' <err.log | sed "s/${esc}\[[0-9;]*m//g" | grep -c '^Downloading')
if [ "$REDRAWS" -gt 10 ] && [ "$REDRAWS" -le 100 ]; then
  echo "redraws in err.log: more than 10 and at most 100"
else
  echo "redraws in err.log: $REDRAWS"
fi
show vfox uninstall alpha@1.0.0

section "run B: NO_COLOR=1"
echo '$ NO_COLOR=1 vfox install -y alpha@1.0.0 >out.log 2>err.log </dev/null'
NO_COLOR=1 vfox install -y alpha@1.0.0 >out.log 2>err.log </dev/null
echo "[exit $?]"
report "B. NO_COLOR=1" out.log err.log
B_ESC=$(nesc err.log)
B_OUT_ESC=$(nesc out.log)
show vfox uninstall alpha@1.0.0

section "run C: NO_COLOR=1 TERM=dumb CI=true"
echo '$ NO_COLOR=1 TERM=dumb CI=true vfox install -y alpha@1.0.0 >out.log 2>err.log </dev/null'
NO_COLOR=1 TERM=dumb CI=true vfox install -y alpha@1.0.0 >out.log 2>err.log </dev/null
echo "[exit $?]"
report "C. NO_COLOR=1 TERM=dumb CI=true" out.log err.log
C_BYTES=$(nbytes err.log)
C_CR=$(ncr err.log)
show vfox uninstall alpha@1.0.0

section "run E: both streams into one pipe, NO_COLOR=1 CI=true"
echo '$ NO_COLOR=1 CI=true vfox install -y alpha@1.0.0 2>&1 </dev/null | cat > both.log'
NO_COLOR=1 CI=true vfox install -y alpha@1.0.0 2>&1 </dev/null | cat >both.log
echo "[exit ${PIPESTATUS[0]}]"
echo "--- both.log: $(nlines both.log) LF-terminated lines, longest line $(mag "$(longest both.log)") bytes"
E_LONGEST=$(longest both.log)
show vfox uninstall alpha@1.0.0

section "a 30 MB archive (alpha@2.0.0), default environment and NO_COLOR=1, files"
echo '$ vfox install -y alpha@2.0.0 >out.log 2>err.log </dev/null'
vfox install -y alpha@2.0.0 >out.log 2>err.log </dev/null
echo "[exit $?]"
report "30 MB, default environment" out.log err.log
BIG_BYTES=$(nbytes err.log)
show vfox uninstall alpha@2.0.0
echo '$ NO_COLOR=1 vfox install -y alpha@2.0.0 >out.log 2>err.log </dev/null'
NO_COLOR=1 vfox install -y alpha@2.0.0 >out.log 2>err.log </dev/null
echo "[exit $?]"
report "30 MB, NO_COLOR=1" out.log err.log
BIG_NC_ESC=$(nesc err.log)
show vfox uninstall alpha@2.0.0

section "for information: ESC bytes that other commands write to a pipe (default | NO_COLOR=1)"
vfox install -y alpha@1.0.0 >/dev/null 2>&1
vfox install -y alpha@1.1.0 >/dev/null 2>&1
activate
vfox use -p alpha@1.1.0 >/dev/null 2>&1
prompt
row() { # row CMD...
  local label="$*" a b
  a=$("$@" 2>/dev/null </dev/null | tr -cd '\033' | wc -c)
  b=$(NO_COLOR=1 "$@" 2>/dev/null </dev/null | tr -cd '\033' | wc -c)
  printf '    %-20s %3d | %d\n' "$label" $((a)) $((b))
}
row vfox list
row vfox list alpha
row vfox current
row vfox info alpha
row vfox search alpha
row vfox alias list
row vfox doctor

section "summary (yes = the behaviour the issue describes)"
yn() { if "$@"; then echo yes; else echo no; fi; }
echo "a file given as stderr receives the bar (CR and ESC bytes): $(yn test "$A_CR" -gt 0 -a "$A_ESC" -gt 0)"
echo "NO_COLOR=1 does not remove the ESC bytes of the bar: $(yn test "$B_ESC" -gt 0)"
echo "NO_COLOR=1 removes the ESC bytes of the messages on stdout: $(yn test "$A_OUT_ESC" -gt 0 -a "$B_OUT_ESC" -eq 0)"
echo "CI=true TERM=dumb does not hide the bar: $(yn test "$C_BYTES" -gt 10000 -a "$C_CR" -gt 100)"
echo "both streams in one pipe give a line longer than 10000 bytes: $(yn test "$E_LONGEST" -gt 10000)"
echo "the 30 MB download writes less than twice as much as the 3 MB one: $(yn test "$BIG_BYTES" -lt $((A_BYTES * 2)))"
echo "the 30 MB download with NO_COLOR=1 still has ESC bytes on stderr: $(yn test "$BIG_NC_ESC" -gt 0)"

kill "$SRV_PID" 2>/dev/null
