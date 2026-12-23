#!/usr/bin/env bash
# probe for version-fox/vfox#1033: vfox activate bash|zsh|fish breaks when vfox's own path has $, ", a backtick or a backslash
# bash runs everywhere, zsh and fish run when they are installed. A Windows file name cannot hold " or \, so those cases are skipped there.
. "${PROBE_LIB:?run this through probe/run-probes.sh}"
newcase selfpath

EXE=
if [ "$PROBE_OS" = windows ]; then EXE=.exe; fi
esc=$(printf '\033')
bel=$(printf '\007')

section "setup: alpha is installed and the project selects alpha@1.1.0"
fakeplugin alpha
show vfox add --source "$CASE/alpha.lua"
show vfox install -y alpha@1.1.0
mkdir -p "$CASE/plain"
printf '[tools]\nalpha = "1.1.0"\n' >"$CASE/proj/.vfox.toml"
show cat "$CASE/proj/.vfox.toml"

# The three sessions. Each starts in a directory without tools, activates the copy of vfox it is given, goes to the
# project and lets the prompt hook run: bash calls _vfox_hook (what PROMPT_COMMAND does), zsh runs its chpwd hook on
# cd, fish gets the fish_prompt event. The last line says whether alpha is on PATH.
BASH_SESSION='cd "$1"
eval "$("$2" activate bash)" || echo "activation failed: $?"
cd "$3"
_vfox_hook
echo "alpha on PATH after the hook: $(echo "$PATH" | grep -c alpha)"'
ZSH_SESSION='cd "$1"
eval "$("$2" activate zsh)" || echo "activation failed: $?"
cd "$3"
echo "alpha on PATH after the hook: $(echo "$PATH" | grep -c alpha)"'
FISH_SESSION='cd $argv[1]
set -l v $argv[2]
$v activate fish | source
cd $argv[3]; emit fish_prompt
echo "alpha on PATH after the hook: "(echo $PATH | grep -c alpha)'

section "the sessions (\$1 = directory without tools, \$2 = the copy of vfox, \$3 = the project)"
printf 'bash -c:\n%s\n\nzsh -f -c:\n%s\n\nfish -c:\n%s\n' "$BASH_SESSION" "$ZSH_SESSION" "$FISH_SESSION"

# line LABEL OUTPUT: the output of one session on one line, joined with |
line() {
  printf '  %s: %s\n' "$1" "$(printf '%s' "$2" | sed "s|$CASE|<CASE>|g" | tr '\n' '|' | sed 's/|$//' | cut -c1-330)"
}

# check WHAT NAME: copy vfox into a directory called NAME, run the three sessions, remove the copy.
check() {
  local dir="$CASE/inst/$2" out
  mkdir -p "$dir" && cp "$PROBE_VFOX_DIR/vfox$EXE" "$dir/vfox$EXE" || {
    echo "cannot create $dir"
    return
  }
  echo "=== vfox installed in a directory whose name has $1:  inst/$2"
  out=$(bash -c "$BASH_SESSION" _ "$CASE/plain" "$dir/vfox$EXE" "$CASE/proj" 2>&1)
  line "bash" "$out"
  if command -v zsh >/dev/null 2>&1; then
    out=$(zsh -f -c "$ZSH_SESSION" _ "$CASE/plain" "$dir/vfox$EXE" "$CASE/proj" 2>&1)
    line "zsh " "$out"
  else
    echo "  zsh : not installed, skipped"
  fi
  if command -v fish >/dev/null 2>&1; then
    out=$(TERM=dumb fish -c "$FISH_SESSION" "$CASE/plain" "$dir/vfox$EXE" "$CASE/proj" 2>&1 |
      sed -e "s/${esc}]7;[^${bel}]*${bel}//g" -e "s/${esc}]7;[^${esc}]*${esc}\\\\//g")
    line "fish" "$out"
  else
    echo "  fish: not installed, skipped"
  fi
  rm -rf "$dir"
}

# One line per shell: "alpha on PATH after the hook: 1" means the hook reached the activated vfox.
echo
check 'a space (control)' 'my tools'
check 'a dollar sign' 'my$tools'
if [ "$PROBE_OS" != windows ]; then
  check 'a double quote' 'my"tools'
fi
check 'a backtick' 'my`tools'
if [ "$PROBE_OS" != windows ]; then
  check 'a backslash' 'my\tools'
fi
check "an apostrophe (control)" "my'tools"
check 'an exclamation mark (control)' 'my!tools'
check 'double braces (control: a fix has to keep this one working)' 'my{{tools}}'

if [ "$PROBE_OS" != windows ]; then
  section 'the replacement of \ by / in activate also reaches the hooks of PowerShell and Nushell (text only, not run)'
  dir=$CASE/inst/'my\tools'
  mkdir -p "$dir" && cp "$PROBE_VFOX_DIR/vfox$EXE" "$dir/vfox$EXE"
  for sh in pwsh nushell; do
    echo "\$ cd plain && inst/'my\\tools'/vfox activate $sh | grep 'env --cleanup'"
    (cd "$CASE/plain" && "$dir/vfox$EXE" activate "$sh" 2>&1 | grep 'env --cleanup' | sed "s|$CASE|<CASE>|g")
  done
  rm -rf "$dir"
fi
