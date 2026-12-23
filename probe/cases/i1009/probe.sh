#!/usr/bin/env bash
# probe for version-fox/vfox#1009: .vfox.toml is saved with os.WriteFile (truncate, then write): a failed save leaves the project file empty or cut off
# platforms: linux macos
# (a file size limit, ulimit -f, is what makes the write fail; Windows has no such limit)
. "${PROBE_LIB:?run this through probe/run-probes.sh}"

# bytes FILE: the size of FILE in bytes (wc pads the number on macOS).
bytes() { wc -c <"$1" | tr -d ' '; }

# clean: keep the temporary directory and the per-session directory out of the transcript.
clean() {
  sed -e "s|/private$PROBE_TMP|<tmp>|g" -e "s|$PROBE_TMP|<tmp>|g" -e 's|/tmp/[0-9][0-9]*-[0-9][0-9]*/|/tmp/<session>/|g'
}

# limited N CMD...: what the issue writes as (ulimit -f N; CMD...), printed with its exit status.
limited() {
  local n=$1
  shift
  echo "\$ (ulimit -f $n; $*)"
  {
    (
      ulimit -f "$n"
      "$@"
    )
    echo "[exit $?]"
  } 2>&1 | clean
}

newcase vfoxtoml
export NO_COLOR=1

section "setup: two installed SDKs, alpha and beta (local test plugins, version 1.0.0), and an activated shell"
fakeplugin alpha 1.0.0 2.0.0
fakeplugin beta 1.0.0
vfox add --source "$CASE/alpha.lua" >/dev/null 2>&1
vfox add --source "$CASE/beta.lua" >/dev/null 2>&1
vfox install -y alpha@1.0.0 >/dev/null 2>&1
vfox install -y alpha@2.0.0 >/dev/null 2>&1
vfox install -y beta@1.0.0 >/dev/null 2>&1
activate
echo "installed: $(vfox list alpha 2>&1 | grep -c '[0-9]') versions of alpha, $(vfox list beta 2>&1 | grep -c '[0-9]') version of beta"

section "1. a file size limit of 0 makes every write fail with EFBIG"
printf '[tools]\nalpha = "1.0.0"\n' >.vfox.toml
echo "before: .vfox.toml has $(bytes .vfox.toml) bytes"
cat .vfox.toml
show vfox current alpha
limited 0 vfox use -p beta@1.0.0
echo "after: .vfox.toml has $(bytes .vfox.toml) bytes"
show vfox current alpha

section "1b. control: the same command without the limit, on a fresh copy of the 24-byte file"
printf '[tools]\nalpha = "1.0.0"\n' >.vfox.toml
show vfox use -p beta@1.0.0
cat .vfox.toml

section "2. a limit below the size of the new file cuts the file off"
# A valid .vfox.toml of about 3 KB: a [tools] table with one tool, then a [notes] table with a long string.
long=$(printf '%3000s' '' | tr ' ' x)
printf '[tools]\nalpha = "1.0.0"\n\n[notes]\ntext = "%s"\n' "$long" >.vfox.toml
echo "before: .vfox.toml has $(bytes .vfox.toml) bytes"
show vfox current alpha
cp .vfox.toml "$CASE/notes.orig"
printf '%s\n' "control (same command, no limit):"
vfox use -p beta@1.0.0 >/dev/null 2>&1
echo "the new .vfox.toml has $(bytes .vfox.toml) bytes"
cp "$CASE/notes.orig" .vfox.toml
limited 2 vfox use -p beta@1.0.0
# How many bytes are left depends on how the OS treats a write that crosses the limit.
echo "after: .vfox.toml has $(bytes .vfox.toml) bytes, the old file had $(bytes "$CASE/notes.orig")"
echo "--- tail of .vfox.toml after:"
tail -c 30 .vfox.toml
echo "<EOF>"
show vfox current alpha
echo '$ vfox env -s bash'
{
  vfox env -s bash >/dev/null
  echo "[exit $?]"
} 2>&1 | clean

section "3. unuse, the global switch of uninstall and install --use save the same way"
printf '[tools]\nalpha = "1.0.0"\nbeta = "1.0.0"\n' >.vfox.toml
echo "project file before: $(bytes .vfox.toml) bytes"
limited 0 vfox unuse -p beta
echo "project file after: $(bytes .vfox.toml) bytes"

vfox use -g alpha@1.0.0 >/dev/null 2>&1
vfox use -g alpha@2.0.0 >/dev/null 2>&1
G=$HOME/.vfox/.vfox.toml
echo "global file before: $(bytes "$G") bytes"
cat "$G"
limited 0 vfox uninstall alpha@2.0.0
echo "global file after: $(bytes "$G") bytes"

limited 0 vfox install -y --use beta@1.0.0
S=$(ls -d "$HOME"/.vfox/tmp/*/ | head -1)
echo "session file after: $(bytes "${S}.vfox.toml") bytes"

section "4. a new .vfox.toml is written in place too: reading a project that has only a .tool-versions migrates it"
mkdir "$CASE/legacy" && cd "$CASE/legacy" || exit 1
printf 'alpha 1.0.0\n' >.tool-versions
echo "files before:" $(ls -A)
limited 0 vfox current alpha
echo "files after:" $(ls -A)
echo ".vfox.toml has $(bytes .vfox.toml) bytes, .tool-versions has $(bytes .tool-versions) bytes"
show vfox current alpha
