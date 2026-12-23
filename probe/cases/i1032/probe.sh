#!/usr/bin/env bash
# probe for version-fox/vfox#1032: `vfox activate bash|zsh` silently replaces an EXIT trap the user already set
# The bash part runs everywhere. The zsh part runs only when zsh is installed.
. "${PROBE_LIB:?run this through probe/run-probes.sh}"
newcase exit-trap
cd "$HOME" || exit 1

# run_shell MARKER INPUT CMD...: like `show`, for an interactive shell that reads INPUT (a file) from stdin.
# Its prompt and job-control notices (stderr) are dropped. Afterwards say whether MARKER was printed.
run_shell() {
  local marker=$1 input=$2 out rc
  shift 2
  echo "\$ $* <$input 2>/dev/null"
  out=$("$@" <"$input" 2>/dev/null)
  rc=$?
  if [ -n "$out" ]; then printf '%s\n' "$out"; fi
  echo "[exit $rc]"
  case "$out" in
    *"$marker"*) echo "=> $marker was printed: the user's trap ran" ;;
    *) echo "=> $marker was NOT printed: the user's trap did not run" ;;
  esac
}

section "bash, baseline: the rc file sets an EXIT trap and does not activate vfox"
cat >.bashrc <<'EOF'
trap 'echo USER-EXIT-TRAP-RAN' EXIT
trap -p EXIT
EOF
show cat .bashrc
run_shell USER-EXIT-TRAP-RAN /dev/null bash --noprofile --rcfile .bashrc -i

section 'bash: the same trap, set before eval "$(vfox activate bash)", as in ~/.bashrc'
cat >.bashrc <<'EOF'
trap 'echo USER-EXIT-TRAP-RAN' EXIT
eval "$(vfox activate bash)"
trap -p EXIT
EOF
show cat .bashrc
run_shell USER-EXIT-TRAP-RAN /dev/null bash --noprofile --rcfile .bashrc -i

if command -v zsh >/dev/null 2>&1; then
  section "zsh, baseline: the lines are typed into zsh -f -i, vfox is not activated"
  cat >zsh-baseline.txt <<'EOF'
trap 'echo USER-TRAP-RAN-42' EXIT
trap
exit
EOF
  show cat zsh-baseline.txt
  run_shell USER-TRAP-RAN-42 zsh-baseline.txt zsh -f -i

  section 'zsh: the same trap, set before eval "$(vfox activate zsh)"'
  cat >zsh-activated.txt <<'EOF'
trap 'echo USER-TRAP-RAN-42' EXIT
eval "$(vfox activate zsh)"
trap
exit
EOF
  show cat zsh-activated.txt
  run_shell USER-TRAP-RAN-42 zsh-activated.txt zsh -f -i
else
  section "zsh: skipped, zsh is not installed"
fi
