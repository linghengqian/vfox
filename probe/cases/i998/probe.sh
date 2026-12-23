#!/usr/bin/env bash
# probe for version-fox/vfox#998: --global=false, --project=false, --unlink=false and --json=false act as if the flag were given
# On Windows the global selections that this bug causes also write the user PATH to the registry: use a disposable runner.
. "${PROBE_LIB:?run this through probe/run-probes.sh}"
newcase flagfalse

# cap VAR CMD...: like show (the command, its output and its exit status), and keeps the output in VAR.
# CAP_LABEL, set for one call, is printed instead of the words of the command (to keep quotes).
cap() {
  local __v=$1 __out __rc
  shift
  echo "\$ ${CAP_LABEL:-$*}"
  CAP_LABEL=
  __out=$("$@" 2>&1)
  __rc=$?
  if [ -n "$__out" ]; then printf '%s\n' "$__out"; fi
  echo "[exit $__rc]"
  printf -v "$__v" '%s' "$__out"
}

# cap_head N VAR CMD...: like cap, but only the first N characters of each output line are printed
# (the script of `vfox env -s bash` is one long PATH line that differs from machine to machine).
cap_head() {
  local __n=$1 __v=$2 __out __rc
  shift 2
  echo "\$ $*"
  __out=$("$@" 2>&1)
  __rc=$?
  if [ -n "$__out" ]; then printf '%s\n' "$__out" | cut -c1-"$__n"; fi
  echo "[exit $__rc]"
  printf -v "$__v" '%s' "$__out"
}

# cap_lines N VAR CMD...: like cap, but only the first N lines of the output are printed
# (the JSON of `vfox info <sdk>@<version>` ends with the time of the installation).
cap_lines() {
  local __n=$1 __v=$2 __out __rc
  shift 2
  echo "\$ $*"
  __out=$("$@" 2>&1)
  __rc=$?
  if [ -n "$__out" ]; then printf '%s\n' "$__out" | head -n "$__n"; fi
  echo "[exit $__rc]"
  printf -v "$__v" '%s' "$__out"
}

# catf LABEL FILE: `cat LABEL` as the issue writes it (~ is the home directory of this run), then the exit status.
catf() {
  echo "\$ cat $1"
  cat "$2"
  echo "[exit $?]"
}

# have LABEL FILE: says whether the file exists.
have() { if [ -f "$2" ]; then echo "$1 exists: yes"; else echo "$1 exists: no"; fi; }

# yn STATUS: "yes" when the status is 0.
yn() { if [ "$1" -eq 0 ]; then echo yes; else echo no; fi; }

# fresh DIR: a new project directory (no .vfox.toml) and no global .vfox.toml.
fresh() {
  mkdir -p "$CASE/$1"
  cd "$CASE/$1" || exit 1
  rm -f "$HOME/.vfox/.vfox.toml"
}

# The test plugin of the issue. Only PostInstall differs from the issue: it has a Windows branch, so that
# the same file installs there too (no `mkdir -p` and no `chmod` on Windows).
cat >alpha.lua <<'LUA'
PLUGIN = {name="alpha", version="0.0.1", description="demo", author="demo", minRuntimeVersion="0.0.0"}
function PLUGIN:Available(ctx) return {{version="1.0.0"}, {version="1.1.0"}, {version="2.0.0"}} end
function PLUGIN:PreInstall(ctx) return {version=ctx.version} end
function PLUGIN:PostInstall(ctx)
  local bin = ctx.sdkInfo["alpha"].path .. "/bin"
  if RUNTIME.osType == "windows" then
    os.execute('mkdir "' .. bin:gsub("/", "\\") .. '" >nul 2>&1')
    local f = assert(io.open(bin .. "/alphatool.cmd", "wb"))
    f:write("@echo off\r\necho alphatool " .. ctx.sdkInfo["alpha"].version .. "\r\n")
    f:close()
    return
  end
  os.execute("mkdir -p '" .. bin .. "'")
  local f = assert(io.open(bin .. "/alphatool", "w"))
  f:write("#!/bin/sh\necho alphatool " .. ctx.sdkInfo["alpha"].version .. "\n")
  f:close()
  os.execute("chmod +x '" .. bin .. "/alphatool'")
end
function PLUGIN:EnvKeys(ctx) return {{key="PATH", value=ctx.path .. "/bin"}} end
LUA

section "vfox version"
show vfox --version

section "setup: vfox add --source ./alpha.lua && vfox install -y alpha@1.0.0 alpha@1.1.0 alpha@2.0.0"
if vfox add --source ./alpha.lua >"$CASE/setup.log" 2>&1 && vfox install -y alpha@1.0.0 alpha@1.1.0 alpha@2.0.0 >>"$CASE/setup.log" 2>&1; then
  echo "setup: ok"
else
  echo "setup: FAILED"
  cat "$CASE/setup.log"
fi

section 'an activated shell: eval "$(vfox activate bash)"'
activate
echo "activated: $(if [ -n "${__VFOX_SHELL:-}" ]; then echo yes; else echo no; fi)"

section "the commands of the issue, in the order of its Actual output (one shell, one project directory)"
cap r1 vfox use --global=false alpha@1.1.0
catf '~/.vfox/.vfox.toml' "$HOME/.vfox/.vfox.toml"
[ -f "$HOME/.vfox/.vfox.toml" ] && grep -q alpha "$HOME/.vfox/.vfox.toml"
s_global=$(yn $?)

cap r2 vfox use --project=false alpha@1.1.0
catf .vfox.toml .vfox.toml
[ -f .vfox.toml ] && grep -q alpha .vfox.toml
s_project=$(yn $?)

if [ -f "$HOME/.vfox/.vfox.toml" ] && grep -q alpha "$HOME/.vfox/.vfox.toml"; then had_global=yes; else had_global=no; fi
cap r3 vfox unuse --global=false alpha
catf '~/.vfox/.vfox.toml' "$HOME/.vfox/.vfox.toml"
if [ "$had_global" = yes ] && ! grep -q alpha "$HOME/.vfox/.vfox.toml"; then s_unuse=yes; else s_unuse=no; fi

cap r4 vfox info --json=false alpha
case "$r4" in "{"*) s_info=yes ;; *) s_info=no ;; esac

CAP_LABEL="vfox info --json=false --format '{{.Name}}' alpha"
cap r5 vfox info --json=false --format '{{.Name}}' alpha
case "$r5" in "use either --format or --json"*) s_infofmt=yes ;; *) s_infofmt=no ;; esac

cap r6 vfox env --json=false -s bash
case "$r6" in "{"*) s_env=yes ;; *) s_env=no ;; esac

cap r7 vfox use -p --unlink=false alpha@1.1.0
catf .vfox.toml .vfox.toml
grep -q 'unlink = true' .vfox.toml
s_unlink=$(yn $?)

section "also: the other places of the Code evidence (each in a new project directory, with no global .vfox.toml)"
# unuse.go: --project=false removes the tool from the project file
fresh unuseproject
cap u0 vfox use -p alpha@1.1.0
catf .vfox.toml .vfox.toml
cap u1 vfox unuse --project=false alpha
catf .vfox.toml .vfox.toml
if grep -q alpha .vfox.toml; then s_unuseproject=no; else s_unuseproject=yes; fi

# info.go: the <sdk>@<version> forms
fresh infoversion
cap_lines 4 i1 vfox info --json=false alpha@1.1.0
case "$i1" in "{"*) s_infover=yes ;; *) s_infover=no ;; esac
cap i2 vfox info --json=false nosuch@1.0.0
case "$i2" in "{"*) s_infomissing=yes ;; *) s_infomissing=no ;; esac

# env.go: --cleanup=false runs the cleanup (Manager.CleanTmp writes ~/.vfox/tmp/.cleanup, once a day) and prints no script
fresh cleanup
have "~/.vfox/tmp/.cleanup" "$HOME/.vfox/tmp/.cleanup"
cap_head 12 e0 vfox env -s bash
have "~/.vfox/tmp/.cleanup" "$HOME/.vfox/tmp/.cleanup"
cap_head 12 e1 vfox env --cleanup=false -s bash
have "~/.vfox/tmp/.cleanup" "$HOME/.vfox/tmp/.cleanup"
if [ -z "$e1" ] && [ -f "$HOME/.vfox/tmp/.cleanup" ]; then s_cleanup=yes; else s_cleanup=no; fi

section "also: -g together with -p (no =false here; nothing is rejected, the global scope wins)"
fresh both
cap b1 vfox use -g -p alpha@1.1.0
have "global file" "$HOME/.vfox/.vfox.toml"
have "project file" .vfox.toml
if [ -f "$HOME/.vfox/.vfox.toml" ] && [ ! -f .vfox.toml ]; then s_both=yes; else s_both=no; fi

section "for comparison: the same commands without the flag (a new project directory, no global .vfox.toml)"
fresh plain
cap c1 vfox use alpha@1.1.0
have "global file" "$HOME/.vfox/.vfox.toml"
have "project file" .vfox.toml
cap c2 vfox use -p alpha@1.1.0
catf .vfox.toml .vfox.toml
CAP_LABEL="vfox info --format '{{.Name}}' alpha"
cap c3 vfox info --format '{{.Name}}' alpha
cap_head 12 c4 vfox env -s bash

section "what the transcript shows (yes = a flag set to false was treated as given)"
echo "use --global=false wrote the global file:                  $s_global"
echo "use --project=false wrote the project file:                $s_project"
echo "unuse --global=false removed alpha from the global file:   $s_unuse"
echo "unuse --project=false removed alpha from the project file: $s_unuseproject"
echo "info --json=false printed JSON:                            $s_info"
echo "info --json=false alpha@1.1.0 printed JSON:                $s_infover"
echo "info --json=false nosuch@1.0.0 printed JSON:               $s_infomissing"
echo "info --json=false --format was refused as a conflict:      $s_infofmt"
echo "env --json=false printed JSON, not the shell script:       $s_env"
echo "env --cleanup=false ran the cleanup, printed no script:    $s_cleanup"
echo "use -p --unlink=false recorded unlink = true:              $s_unlink"
echo
echo "not a =false case: use -g -p wrote the global file only:   $s_both"
