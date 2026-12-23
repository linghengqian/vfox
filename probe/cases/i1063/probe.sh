#!/usr/bin/env bash
# probe for version-fox/vfox#1063: files and directories unpacked from an archive get the extraction time, not the stored one
. "${PROBE_LIB:?run this through probe/run-probes.sh}"
newcase archive-times

SRV=${PROBE_SRV:?the runner builds srv.go}
ESC=$(printf '\033')
export TZ=UTC
export COPYFILE_DISABLE=1 # macOS tar: no ._ files in the archive

# times DIR: the modification time of every entry below DIR (UTC, to the second); a time after 2010 is printed as
# "extraction time", so that the transcript does not change from run to run (the archive stores 1999 to 2002).
times() { "$SRV" -ls "$1" -fresh-after 2010-01-01; }
# check: the last line of "To reproduce", plus the same comparison to the nanosecond (the -nt of an old bash may
# compare whole seconds, and both files are written within the same second)
check() {
  if [ pubspec.yaml -nt pubspec.lock ]; then echo "pubspec.yaml is newer than pubspec.lock"; else echo "pubspec.yaml is not newer than pubspec.lock"; fi
  printf 'to the nanosecond: '
  "$SRV" -newer pubspec.yaml -than pubspec.lock
}
# normalize: drop what changes from run to run in the output of vfox (colours, progress bar, temporary and download directories)
normalize() {
  tr '\r' '\n' | sed -e "s/${ESC}\[[0-9;]*m//g" -e '/^Downloading\.\.\./d' -e "s|${PROBE_TMP}|<tmp>|g" -e 's/\.download-[0-9]*/.download-N/g' | grep -v '^$'
}

section "versions"
show vfox --version
echo "tar: $(tar --version 2>&1 | head -n 1)"

# arc.lua is the plugin of the issue
cat >arc.lua <<'EOF'
PLUGIN = {name="arc", version="0.0.1", description="demo", author="demo", minRuntimeVersion="0.0.0"}
function PLUGIN:Available(ctx) return {{version="1.0.0"}} end
function PLUGIN:PreInstall(ctx) return {version=ctx.version, url="http://127.0.0.1:8080/sdk.tar.gz"} end
function PLUGIN:EnvKeys(ctx) return {{key="PATH", value=ctx.path .. "/bin"}} end
EOF

section "the archive: pubspec.lock is stored one second newer than pubspec.yaml, and is listed first"
# the commands of "To reproduce"; touch -t instead of the GNU-only touch -d
mkdir -p src/sdk-1.0/bin src/sdk-1.0/lib www && cd src
printf '#!/bin/sh\necho tool\n' >sdk-1.0/bin/tool && chmod +x sdk-1.0/bin/tool
echo lock >sdk-1.0/pubspec.lock
echo yaml >sdk-1.0/pubspec.yaml
echo so >sdk-1.0/lib/x.so
touch -t 200102030405.06 sdk-1.0/bin/tool sdk-1.0/pubspec.yaml sdk-1.0/lib/x.so
touch -t 200102030405.07 sdk-1.0/pubspec.lock
touch -t 200006151200.00 sdk-1.0/bin sdk-1.0/lib
tar -czf ../www/sdk.tar.gz sdk-1.0/pubspec.lock sdk-1.0/pubspec.yaml sdk-1.0/bin sdk-1.0/lib
cd ..
# the file server that "To reproduce" leaves to the reader
"$SRV" -addr 127.0.0.1:8080 -dir www &
SRV_PID=$!
trap 'kill "$SRV_PID" 2>/dev/null' EXIT
waitfor_port 8080 || {
  echo "the file server did not start"
  exit 1
}

section "tar -xzf sdk.tar.gz --strip-components=1 -C ref: the times the archive stores"
mkdir ref
show tar -xzf www/sdk.tar.gz --strip-components=1 -C ref
cd ref
show times .
show check
cd ..

section "vfox add, vfox install"
show vfox add --source ./arc.lua 2>&1 | normalize
show vfox install -y arc@1.0.0 2>&1 | normalize

section "the unpacked SDK: ~/.vfox/cache/arc/v-1.0.0/arc-1.0.0"
cd "$HOME/.vfox/cache/arc/v-1.0.0/arc-1.0.0" || exit 1
show times .
show check
exit 0
