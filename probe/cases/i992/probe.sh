#!/usr/bin/env bash
# probe for version-fox/vfox#992: use -p and unuse -p overwrite a .tool-versions with TOML
. "${PROBE_LIB:?run this through probe/run-probes.sh}"
LC_ALL=C
export LC_ALL
newcase tv

checked=0
rewritten=0

# remember FILE LABEL: keep the bytes of FILE under LABEL and print them
remember() {
  mkdir -p "$CASE/keep"
  cp "$1" "$CASE/keep/$2"
  echo "# $1 before:"
  cat "$1"
}

# verdict FILE LABEL [control]: say whether FILE still has the bytes kept under LABEL.
# Every call that is not a control counts as one case; a rewritten file counts as a case of the bug.
verdict() {
  local same=yes
  if cmp -s "$1" "$CASE/keep/$2"; then
    echo "check: $1 byte for byte unchanged: yes"
  else
    echo "check: $1 byte for byte unchanged: NO, it was rewritten"
    same=no
  fi
  if [ "${3:-}" != control ]; then
    checked=$((checked + 1))
    if [ "$same" = no ]; then rewritten=$((rewritten + 1)); fi
  fi
}

# readonly_works: true when the current directory refuses new files after chmod 555.
# It does not for root, nor on a file system without POSIX permissions (Windows).
readonly_works() {
  if (: >.probe-write) 2>/dev/null; then
    rm -f .probe-write
    return 1
  fi
  return 0
}

skipped_readonly() {
  echo "skipped: this directory still accepts new files after chmod 555 (root, or no POSIX permissions)"
}

section "setup: the demo plugin alpha (1.0.0, 1.1.0), added and installed as the issue says"
cd "$CASE" || exit 1
if [ "$PROBE_OS" = windows ]; then
  # portability change: the issue's alpha.lua runs mkdir -p and chmod through os.execute, which cmd.exe lacks
  fakeplugin alpha 1.0.0 1.1.0
else
  cat >alpha.lua <<'LUA'
PLUGIN = {name="alpha", version="0.0.1", description="demo", author="demo", minRuntimeVersion="0.0.0"}
function PLUGIN:Available(ctx) return {{version="1.0.0"}, {version="1.1.0"}} end
function PLUGIN:PreInstall(ctx) return {version=ctx.version} end
function PLUGIN:PostInstall(ctx)
  local bin = ctx.sdkInfo["alpha"].path .. "/bin"
  os.execute("mkdir -p '" .. bin .. "'")
  local f = assert(io.open(bin .. "/alphatool", "w"))
  f:write("#!/bin/sh\necho alphatool " .. ctx.sdkInfo["alpha"].version .. "\n")
  f:close()
  os.execute("chmod +x '" .. bin .. "/alphatool'")
end
function PLUGIN:EnvKeys(ctx) return {{key="PATH", value=ctx.path .. "/bin"}} end
LUA
fi
show vfox add --source ./alpha.lua
show vfox install -y alpha@1.1.0
activate

# Steps 1 to 3 of the issue run in one project directory, as there (newcase made it; it is "mkdir proj && cd proj").
# Step 3 needs the .vfox/ that step 1 leaves behind: without it use -p stops earlier (see extra D).
cd "$CASE/proj" || exit 1

section "1. only an asdf fallback line, no line vfox can use: use -p"
printf 'python 3.12.0 3.11.0\n' >.tool-versions
remember .tool-versions s1
show vfox use -p alpha@1.1.0
show cat .tool-versions
show ls -A
verdict .tool-versions s1

section "2. the same file, and the SDK is not even set: unuse -p"
printf 'python 3.12.0 3.11.0\n' >.tool-versions
# probe only: nothing to remove while the bug is there; once it is fixed, step 1 has made a .vfox.toml
rm -f .vfox.toml
remember .tool-versions s2
show vfox unuse -p alpha
show cat .tool-versions
show ls -A
verdict .tool-versions s2

section "3. an ordinary .tool-versions in a directory where .vfox.toml cannot be created: use -p"
printf 'python 3.12.0\n' >.tool-versions
rm -f .vfox.toml
remember .tool-versions s3
chmod 555 .
if readonly_works; then
  show vfox use -p alpha@1.1.0
  show cat .tool-versions
  show ls -A
  verdict .tool-versions s3
else
  skipped_readonly
fi
chmod 755 .

section "4. asdf's global file in HOME: use -p"
cd "$HOME" || exit 1
printf '# asdf global\nnodejs 20.1.0 18.0.0\n' >.tool-versions
remember .tool-versions s4
show vfox use -p alpha@1.1.0
# the issue's "cat ~/.tool-versions": the same file, written relative so that the transcript has no temporary path
show cat .tool-versions
show ls -A
verdict .tool-versions s4

section "control: an ordinary .tool-versions in a writable directory: use -p"
mkdir "$CASE/ctl" && cd "$CASE/ctl" || exit 1
printf 'python 3.12.0\n' >.tool-versions
remember .tool-versions ctl
show vfox use -p alpha@1.1.0
show cat .tool-versions
show cat .vfox.toml
show ls -A
verdict .tool-versions ctl control

section "extra A (not in the issue): a comment-only .tool-versions, use -p"
mkdir "$CASE/extra-a" && cd "$CASE/extra-a" || exit 1
printf '# tools of this project\n' >.tool-versions
remember .tool-versions xa
show vfox use -p alpha@1.1.0
show cat .tool-versions
show ls -A
verdict .tool-versions xa

section "extra B (not in the issue): an empty .tool-versions, unuse -p"
mkdir "$CASE/extra-b" && cd "$CASE/extra-b" || exit 1
: >.tool-versions
remember .tool-versions xb
echo "# size before: $(wc -c <.tool-versions | tr -d ' ') bytes"
show vfox unuse -p alpha
show cat .tool-versions
echo "# size after: $(wc -c <.tool-versions | tr -d ' ') bytes"
show ls -A
verdict .tool-versions xb

section "extra C (not in the issue): a new read-only directory, an ordinary .tool-versions, unuse -p"
mkdir "$CASE/extra-c" && cd "$CASE/extra-c" || exit 1
printf 'python 3.12.0\n' >.tool-versions
remember .tool-versions xc
chmod 555 .
if readonly_works; then
  show vfox unuse -p alpha
  show cat .tool-versions
  show ls -A
  verdict .tool-versions xc
else
  skipped_readonly
fi
chmod 755 .

section "extra D (not in the issue): step 3 on its own, in a new directory that has no .vfox yet: use -p"
mkdir "$CASE/extra-d" && cd "$CASE/extra-d" || exit 1
printf 'python 3.12.0\n' >.tool-versions
remember .tool-versions xd
chmod 555 .
if readonly_works; then
  show vfox use -p alpha@1.1.0
  show cat .tool-versions
  show ls -A
  verdict .tool-versions xd control
else
  skipped_readonly
fi
chmod 755 .

section "extra E (not in the issue): can vfox read back what use -p just wrote? (fallback-only .tool-versions)"
mkdir "$CASE/extra-e" && cd "$CASE/extra-e" || exit 1
printf 'python 3.12.0 3.11.0\n' >.tool-versions
show vfox use -p alpha@1.1.0
show vfox current alpha

section "extra F (not in the issue): use -p alpha@system, which saves through another function than use -p alpha@1.1.0"
mkdir "$CASE/extra-f" && cd "$CASE/extra-f" || exit 1
printf 'python 3.12.0 3.11.0\n' >.tool-versions
remember .tool-versions xf
show vfox use -p alpha@system
show cat .tool-versions
show ls -A
verdict .tool-versions xf

section "summary"
echo "cases checked: $checked; .tool-versions rewritten in: $rewritten (0 once the bug is fixed)"
chmod 755 "$CASE/proj" "$CASE/extra-c" "$CASE/extra-d" 2>/dev/null
exit 0
