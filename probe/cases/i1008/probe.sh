#!/usr/bin/env bash
# probe for version-fox/vfox#1008: a shell that inherits __VFOX_* reuses the parent shell's session directory
. "${PROBE_LIB:?run this through probe/run-probes.sh}"

# Shows two things about a shell B that inherits the __VFOX_* variables of a shell A and runs
# `eval "$(vfox activate bash)"` again, as a tmux pane or a nested bash does:
#   1. B gets A's session directory, so `vfox use -s` in B changes the version in A;
#   2. the directory is named after A's pid, so the daily cleanup removes it once A has exited,
#      although B still runs. The next day is made with two time zones (Go on Windows ignores TZ,
#      so that part is skipped there).
# Each part has a control in which B starts without __VFOX_PID and __VFOX_CURTMPPATH.
#
# The shells of this probe are child bash processes started with --norc --noprofile, so the probe itself
# never activates vfox. PROBE_LIB is exported for the scripts that source the helpers below.
PROBE_LIB=${PROBE_LIB:?run this through probe/run-probes.sh}
MAIN_PID=$$
export PROBE_LIB MAIN_PID

# setup NAME: a fresh case with the SDK "alpha" (versions 1.0.0 and 2.0.0) installed.
setup() {
  newcase "$1"
  fakeplugin alpha 1.0.0 2.0.0
  vfox add --source "$CASE/alpha.lua" >/dev/null 2>&1
  vfox install -y alpha@1.0.0 >/dev/null 2>&1
  vfox install -y alpha@2.0.0 >/dev/null 2>&1
  export CASE
}

# h.sh: helpers that every shell script of the probe sources.
write_helpers() {
  cat >"$CASE/h.sh" <<'EOF'
. "$PROBE_LIB"
# desc_dir DIR: DIR with the home directory, the date and the process ids replaced, so the transcript is stable.
desc_dir() {
  printf '%s\n' "$1" | sed \
    -e 's|^.*[/\\]\.vfox[/\\]tmp[/\\]|~/.vfox/tmp/|' \
    -e 's|/[0-9]\{8\}-\([0-9][0-9]*\)$|/<date>-\1|' \
    -e "s|-${A_PID:-x}\$|-<pid of A>|" \
    -e "s|-${B_PID:-x}\$|-<pid of B>|" \
    -e 's|-[0-9][0-9]*$|-<another pid>|'
}
# list_dirs: the session directories below ~/.vfox/tmp, named as desc_dir does. The directory that the commands
# of the probe itself (vfox add, vfox install) made is left out.
list_dirs() {
  local f
  for f in "$HOME/.vfox/tmp"/*; do
    [ -d "$f" ] || continue
    case "$f" in *-"$MAIN_PID") continue ;; esac
    desc_dir "$f"
  done
  return 0
}
yesno() { if "$@"; then echo yes; else echo no; fi; }
# tool: run alphatool the way a prompt would find it; bash prints a path and a line number, so say it plainly.
tool() {
  echo '$ alphatool'
  if command -v alphatool >/dev/null 2>&1; then alphatool; else echo "alphatool: command not found"; fi
}
EOF
}

# --- part 1: use -s of the pane changes the version in the first shell -------------------------------------

# a1.sh: shell A, the user's first shell (what ~/.bashrc does), which then starts shell B.
write_part1() {
  cat >"$CASE/a1.sh" <<'EOF'
. "$CASE/h.sh"
eval "$(vfox activate bash)"
A_PID=$$
export A_PID A_DIR="$__VFOX_CURTMPPATH"
echo "A: __VFOX_PID is the pid of A: $(yesno [ "$__VFOX_PID" = "$$" ])"
echo "A: session directory: $(desc_dir "$__VFOX_CURTMPPATH")"
show vfox use -s alpha@1.0.0
_vfox_hook
tool
section "shell B: a tmux pane or a bash typed in A; it inherits what A exported and runs vfox activate again"
TMUX=x bash --norc --noprofile "$CASE/b1.sh"
section "the next prompt of A (A never ran vfox use again)"
_vfox_hook
tool
section "session directories below ~/.vfox/tmp"
B_PID=$(cat "$CASE/b.pid")
list_dirs
EOF
  cat >"$CASE/b1.sh" <<'EOF'
. "$CASE/h.sh"
if [ -n "${B_UNSET:-}" ]; then
  # What a fix in vfox activate amounts to: B starts without the session of A.
  echo "B: unset __VFOX_PID __VFOX_CURTMPPATH before activating"
  unset __VFOX_PID __VFOX_CURTMPPATH
fi
eval "$(vfox activate bash)"
B_PID=$$
echo "$B_PID" >"$CASE/b.pid"
echo "B: __VFOX_PID is the pid of B: $(yesno [ "$__VFOX_PID" = "$$" ])"
echo "B: session directory: $(desc_dir "$__VFOX_CURTMPPATH")"
echo "B: the same session directory as A: $(yesno [ "$__VFOX_CURTMPPATH" = "$A_DIR" ])"
show vfox use -s alpha@2.0.0
EOF
}

# --- part 2: the daily cleanup removes the directory under a live shell -------------------------------------

# a2.sh: shell A starts on "day 1" and exits. b2.sh: shell B, a pane that was started with A's variables.
write_part2() {
  cat >"$CASE/a2.sh" <<'EOF'
. "$CASE/h.sh"
eval "$(vfox activate bash)"
A_PID=$$
echo "A: __VFOX_PID is the pid of A: $(yesno [ "$__VFOX_PID" = "$$" ])"
echo "A: session directory: $(desc_dir "$__VFOX_CURTMPPATH")"
vfox use -s alpha@1.0.0 >/dev/null
_vfox_hook
{ env | grep '^__VFOX_'; echo "PATH=$PATH"; } >"$CASE/a.env"
EOF
  cat >"$CASE/b2.sh" <<'EOF'
. "$CASE/h.sh"
A_PID=$__VFOX_PID
if [ -n "${B_UNSET:-}" ]; then
  echo "B: unset __VFOX_PID __VFOX_CURTMPPATH before activating"
  unset __VFOX_PID __VFOX_CURTMPPATH
fi
eval "$(vfox activate bash)"
B_PID=$$
echo "B: __VFOX_PID is the pid of B: $(yesno [ "$__VFOX_PID" = "$$" ])"
echo "B: session directory: $(desc_dir "$__VFOX_CURTMPPATH")"
show vfox use -s alpha@2.0.0
_vfox_hook
tool
section "the next day: any terminal runs the daily cleanup (the EXIT trap of every shell does)"
# The exit of A wrote the once-per-day marker of day 1. With two time zones it can still count as "today" in
# the zone of day 2, so remove it.
rm -f "$HOME/.vfox/tmp/.cleanup"
show env TZ=Etc/GMT-14 vfox env --cleanup
echo "session directories below ~/.vfox/tmp:"
list_dirs
_vfox_hook
echo "the next prompt of B:"
tool
show vfox current alpha
EOF
}

# day_two NAME [B_UNSET]: A starts and exits on day 1 (time zone UTC-12), B starts from its variables, and
# the cleanup runs on day 2 (time zone UTC+14, 26 hours ahead, so it is always a later calendar day).
day_two() {
  setup "$1"
  write_helpers
  write_part2
  export TZ=Etc/GMT+12
  bash --norc --noprofile "$CASE/a2.sh"
  echo "A has exited"
  (
    while IFS= read -r line; do export "$line"; done <"$CASE/a.env"
    if [ -n "${2:-}" ]; then export B_UNSET=1; fi
    exec bash --norc --noprofile "$CASE/b2.sh"
  )
  unset TZ
}

section "vfox"
newcase version
show vfox --version

section "shells A and B, as in the issue"
setup nested
write_helpers
write_part1
bash --norc --noprofile "$CASE/a1.sh"

section "control: the same, with B starting without __VFOX_PID and __VFOX_CURTMPPATH"
setup control
write_helpers
write_part1
B_UNSET=1 bash --norc --noprofile "$CASE/a1.sh"

# Go on Windows ignores TZ, so the next day cannot be simulated there.
newcase tzcheck
TZ=Etc/GMT+12 vfox list >/dev/null 2>&1
TZ=Etc/GMT-14 vfox list >/dev/null 2>&1
if [ "$(ls "$HOME/.vfox/tmp" | wc -l | tr -d ' ')" != 2 ]; then
  section "the next day"
  echo "skipped: vfox does not honour TZ on this platform ($PROBE_OS)"
  exit 0
fi

section "the next day: A has exited, B was started with A's variables, and the cleanup runs"
day_two cleanup

section "control for the next day: B starts without __VFOX_PID and __VFOX_CURTMPPATH"
day_two cleanup-control unset
