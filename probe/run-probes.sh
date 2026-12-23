#!/usr/bin/env bash
# Run the probe scripts of a directory and keep one normalized transcript per probe.
#   run-probes.sh CASES_DIR OUT_DIR [TIMEOUT_SECONDS] [NAME...]
# CASES_DIR/NAME/probe.sh is run with bash, vfox on PATH. If CASES_DIR/NAME/srv.go exists and `go` is installed
# it is built and PROBE_SRV points at the executable; else CASES_DIR/NAME/srv is used when present.
# OUT_DIR/NAME.txt: stdout and stderr with colours, CRs and the scratch directory removed, ending in a status line.
# Portable on purpose: bash 3.2 (macOS), Git Bash (Windows), GNU userland (Linux). No `timeout` command needed.
set -u
cases=${1:?cases dir}
out=${2:?out dir}
tmo=${3:-90}
shift 3 2>/dev/null || shift $#
here=$(cd "$(dirname "$0")" && pwd)
export PROBE_LIB=$here/probe-lib.sh
mkdir -p "$out"
# absolute paths: srv.go is built from another directory
cases=$(cd "$cases" && pwd)
out=$(cd "$out" && pwd)
esc=$(printf '\033')

# run_limited SECONDS CMD...: run a command, kill it after SECONDS; returns its status (124 on timeout).
run_limited() {
  local secs=$1
  shift
  "$@" &
  local pid=$!
  (
    sleep "$secs"
    if kill -0 "$pid" 2>/dev/null; then
      echo "[runner] timeout after ${secs}s" >&2
      kill -TERM "$pid" 2>/dev/null
      sleep 2
      kill -KILL "$pid" 2>/dev/null
    fi
  ) &
  local watcher=$!
  wait "$pid"
  local rc=$?
  kill "$watcher" 2>/dev/null
  wait "$watcher" 2>/dev/null
  return $rc
}

# escape_re TEXT: TEXT as a basic regular expression that matches it literally.
escape_re() { printf '%s' "$1" | sed 's/[][\.*^$|/]/\\&/g'; }

names=("$@")
if [ ${#names[@]} -eq 0 ]; then
  names=()
  for d in "$cases"/*/; do
    [ -f "${d}probe.sh" ] && names+=("$(basename "$d")")
  done
fi

if [ ${#names[@]} -eq 0 ]; then
  echo "no probes in $cases"
  exit 0
fi
for name in "${names[@]}"; do
  d=$cases/$name
  [ -f "$d/probe.sh" ] || {
    echo "no probe: $name"
    continue
  }
  # A probe may declare, in its first lines:  "# platforms: linux macos windows"  and  "# needs: zsh fish pwsh"
  case "$(uname -s)" in
    Linux*) this_os=linux ;;
    Darwin*) this_os=macos ;;
    MINGW* | MSYS* | CYGWIN*) this_os=windows ;;
    *) this_os=other ;;
  esac
  plat=$(head -20 "$d/probe.sh" | sed -n 's/^# platforms: *//p' | head -1)
  if [ -n "$plat" ]; then
    case " $plat " in
      *" $this_os "*) ;;
      *)
        echo "skipped: platforms: $plat" >"$out/$name.txt"
        echo "$name: skipped (platforms: $plat)"
        continue
        ;;
    esac
  fi
  missing=""
  for tool in $(head -20 "$d/probe.sh" | sed -n 's/^# needs: *//p' | head -1); do
    command -v "$tool" >/dev/null 2>&1 || missing="$missing $tool"
  done
  if [ -n "$missing" ]; then
    echo "skipped: missing$missing" >"$out/$name.txt"
    echo "$name: skipped (missing$missing)"
    continue
  fi
  work=$(mktemp -d 2>/dev/null || mktemp -d -t vfoxprobe)
  export PROBE_TMP=$work
  unset PROBE_SRV
  if [ -f "$d/srv.go" ] && command -v go >/dev/null 2>&1; then
    exe=srv
    [ "$(uname -s | cut -c1-5)" = MINGW ] && exe=srv.exe
    if (cd "$work" && go build -o "$work/$exe" "$d/srv.go") >"$work/srv-build.log" 2>&1; then
      export PROBE_SRV=$work/$exe
    else
      echo "[runner] srv.go did not build:" >"$out/$name.raw"
      cat "$work/srv-build.log" >>"$out/$name.raw"
    fi
  elif [ -f "$d/srv" ]; then
    export PROBE_SRV=$d/srv
  fi
  start=$(date +%s)
  run_limited "$tmo" "${PROBE_BASH:-bash}" "$d/probe.sh" >>"$out/$name.raw" 2>&1
  rc=$?
  end=$(date +%s)

  # normalize: colours, CR, the scratch directory in every spelling the OS can print
  cp "$out/$name.raw" "$out/$name.tmp"
  sed "s/${esc}\[[0-9;?]*[a-zA-Z]//g" "$out/$name.tmp" | tr -d '\r' >"$out/$name.txt"
  spellings="$work"
  if command -v cygpath >/dev/null 2>&1; then
    spellings="$spellings
$(cygpath -w "$work")
$(cygpath -m "$work")
$(cygpath -w "$work" | sed 's/\\/\\\\/g')"
  fi
  printf '%s\n' "$spellings" | while IFS= read -r sp; do
    [ -n "$sp" ] && printf 's|%s|<TMP>|g\n' "$(escape_re "$sp")"
  done >"$out/$name.sed"
  sed -f "$out/$name.sed" "$out/$name.txt" >"$out/$name.tmp" && mv "$out/$name.tmp" "$out/$name.txt"
  rm -f "$out/$name.sed" "$out/$name.tmp"
  printf '\n[runner] probe exit status %s, %ss\n' "$rc" "$((end - start))" >>"$out/$name.txt"
  echo "$name: exit $rc, $((end - start))s, $(wc -l <"$out/$name.txt" | tr -d ' ') lines"
  rm -rf "$work" 2>/dev/null
done
