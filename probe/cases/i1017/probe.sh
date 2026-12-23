#!/usr/bin/env bash
# probe for version-fox/vfox#1017: anything a plugin prints during `vfox env` / `vfox activate` becomes shell code
. "${PROBE_LIB:?run this through probe/run-probes.sh}"
exec 2>&1
newcase noisy
PATH_START=$PATH

# on_path: is the SDK's bin directory on PATH of this shell?
on_path() {
  case ":$PATH:" in
    *"/.vfox/sdks/$1/bin:"*) echo yes ;;
    *) echo no ;;
  esac
}

# hook: what bash does before a prompt. The location bash puts in front of its own complaints is cut off.
hook() {
  _vfox_hook 2>"$PROBE_TMP/hook.err"
  local rc=$?
  sed -e 's|^.*: line [0-9]*: |bash: |' "$PROBE_TMP/hook.err"
  return $rc
}

# run CMD...: like show, but stdout and stderr are merged and the output ends with a newline.
run() {
  echo "\$ $*"
  "$@" >"$PROBE_TMP/run.out" 2>&1
  local rc=$?
  awk '{ print }' "$PROBE_TMP/run.out" | tr -d '\r'
  echo "[exit $rc]"
  return 0
}

# streams CMD...: run a command and show its stdout and its stderr separately, on one line each.
# The long export line is shortened.
streams() {
  "$@" >"$PROBE_TMP/split.out" 2>"$PROBE_TMP/split.err"
  printf '  stdout: '
  awk '{ sub(/^export PATH=.*/, "export PATH=..."); printf "%s|", $0 } END { print "" }' "$PROBE_TMP/split.out" | tr -d '\r'
  printf '  stderr: '
  awk '{ printf "%s|", $0 } END { print "" }' "$PROBE_TMP/split.err" | tr -d '\r'
}

section "vfox version"
vfox --version

# The demo plugin of the issue. Only PostInstall differs from the issue: the extra branch makes it work on Windows.
cat >noisy.lua <<'LUA'
PLUGIN = {name = "noisy", version = "0.0.1", description = "x", author = "x", minRuntimeVersion = "0.0.0"}
function PLUGIN:Available(ctx) return {{version = "1.0.0"}} end
function PLUGIN:PreInstall(ctx) return {version = ctx.version} end
function PLUGIN:PostInstall(ctx)
  local bin = ctx.sdkInfo["noisy"].path .. "/bin"
  if RUNTIME.osType == "windows" then
    os.execute('mkdir "' .. bin:gsub("/", "\\") .. '" >nul 2>&1')
    local f = assert(io.open(bin .. "/noisytool.cmd", "wb")); f:write("@echo off\r\necho noisytool\r\n"); f:close()
  else
    os.execute("mkdir -p '" .. bin .. "'")
    local f = assert(io.open(bin .. "/noisytool", "w")); f:write("#!/bin/sh\necho noisytool\n"); f:close()
    os.execute("chmod +x '" .. bin .. "/noisytool'")
  end
end
function PLUGIN:EnvKeys(ctx)
  local mode = os.getenv("NOISY")
  if mode == "warn"  then print("warning: could not read /etc/os-release") end
  if mode == "quote" then print("Don't panic: using the fallback layout") end
  return {{key = "PATH", value = ctx.path .. "/bin"}}
end
LUA

section "setup"
show vfox add --source ./noisy.lua
show vfox install -y noisy@1.0.0
activate
show vfox use -p noisy@1.0.0

section "1. the text the shell hook evals at every prompt, vfox env -s bash (NOISY=warn)"
run env NOISY=warn vfox env -s bash

section "2. the hook with a cold cache (NOISY=warn): bash evals the output"
PATH_BEFORE=$PATH
export NOISY=warn
touch .vfox.toml
show hook
echo "SDK on PATH: $(on_path noisy)"
section "2b. the next prompt, nothing touched"
show hook
echo "SDK on PATH: $(on_path noisy)"
section "2c. and the one after that"
show hook
echo "SDK on PATH: $(on_path noisy)"

section "3. a message with an apostrophe (NOISY=quote), started again without the SDK on PATH"
PATH=$PATH_BEFORE
hash -r
export NOISY=quote
touch .vfox.toml
show hook
echo "SDK on PATH: $(on_path noisy)"
section "3b. the next prompt, nothing touched"
show hook
echo "SDK on PATH: $(on_path noisy)"

section "4. vfox env --json (read by editor integrations), NOISY=warn"
run env NOISY=warn vfox env --json

section "5. vfox activate bash (eval-ed once by ~/.bashrc), first 3 lines, NOISY=warn"
echo '$ NOISY=warn vfox activate bash | head -3'
env NOISY=warn vfox activate bash | head -3 | sed -e 's|__VFOX_CURTMPPATH=.*|__VFOX_CURTMPPATH=...|'

section "6. control: vfox exec keeps the plugin output off stdout"
if [ "$PROBE_OS" = windows ]; then
  env NOISY=warn vfox exec noisy@1.0.0 -- cmd //c noisytool.cmd >"$PROBE_TMP/exec.out" 2>"$PROBE_TMP/exec.err"
else
  env NOISY=warn vfox exec noisy@1.0.0 -- noisytool >"$PROBE_TMP/exec.out" 2>"$PROBE_TMP/exec.err"
fi
echo "[exit $?]"
printf 'stdout: '
awk '{ print }' "$PROBE_TMP/exec.out" | tr -d '\r'
printf 'stderr: '
awk '{ print }' "$PROBE_TMP/exec.err" | tr -d '\r'

# ---- additional checks, not part of the issue's commands ----
unset NOISY
PATH=$PATH_START
export PATH
hash -r

section "7. which output channels of a plugin reach the stdout of vfox env -s bash (slow path each time)"
newcase chan
cat >chan.lua <<'LUA'
PLUGIN = {name = "chan", version = "0.0.1", description = "x", author = "x", minRuntimeVersion = "0.0.0"}
function PLUGIN:Available(ctx) return {{version = "1.0.0"}} end
function PLUGIN:PreInstall(ctx) return {version = ctx.version} end
function PLUGIN:PostInstall(ctx)
  local bin = ctx.sdkInfo["chan"].path .. "/bin"
  if RUNTIME.osType == "windows" then
    os.execute('mkdir "' .. bin:gsub("/", "\\") .. '" >nul 2>&1')
  else
    os.execute("mkdir -p '" .. bin .. "'")
  end
end
function PLUGIN:EnvKeys(ctx)
  local mode = os.getenv("CHAN")
  if mode == "print"    then print("PRINT-LINE") end
  if mode == "io.write" then io.write("IOWRITE-LINE\n") end
  if mode == "stdout"   then io.stdout:write("IOSTDOUT-LINE\n") end
  if mode == "stderr"   then io.stderr:write("IOSTDERR-LINE\n") end
  if mode == "execute"  then os.execute("echo EXECUTE-CHILD-LINE") end
  if mode == "popen-r"  then local p = io.popen("echo POPEN-R-CHILD-LINE"); p:close() end
  if mode == "popen-w"  then local p = io.popen("echo POPEN-W-CHILD-LINE", "w"); p:close() end
  return {{key = "PATH", value = ctx.path .. "/bin"}}
end
LUA
vfox add --source ./chan.lua >/dev/null 2>&1
vfox install -y chan@1.0.0 >/dev/null 2>&1
activate
vfox use -p chan@1.0.0 >/dev/null 2>&1
for mode in print io.write stdout stderr execute popen-r popen-w; do
  echo "CHAN=$mode"
  touch .vfox.toml
  streams env CHAN=$mode vfox env -s bash
done

section "8. a plugin that registers legacyFilenames is loaded at every prompt, before the cache is looked at"
newcase legacy
cat >legacy.lua <<'LUA'
PLUGIN = {name = "legacy", version = "0.0.1", description = "x", author = "x", minRuntimeVersion = "0.0.0", legacyFilenames = {".legacyrc"}}
print("load-time: plugin loaded")
function PLUGIN:Available(ctx) return {{version = "1.0.0"}} end
function PLUGIN:PreInstall(ctx) return {version = ctx.version} end
function PLUGIN:PostInstall(ctx)
  local bin = ctx.sdkInfo["legacy"].path .. "/bin"
  if RUNTIME.osType == "windows" then
    os.execute('mkdir "' .. bin:gsub("/", "\\") .. '" >nul 2>&1')
  else
    os.execute("mkdir -p '" .. bin .. "'")
  end
end
function PLUGIN:ParseLegacyFile(ctx)
  print("ParseLegacyFile: reading " .. ctx.filename)
  return {version = "1.0.0"}
end
function PLUGIN:EnvKeys(ctx)
  print("EnvKeys: called")
  return {{key = "PATH", value = ctx.path .. "/bin"}}
end
LUA
vfox add --source ./legacy.lua >/dev/null 2>&1
vfox install -y legacy@1.0.0 >/dev/null 2>&1
echo "a directory without any version file; the plugin is added but no project selects it:"
streams vfox env -s bash
activate >/dev/null 2>&1
vfox use -p legacy@1.0.0 >/dev/null 2>&1
echo "a project that selects it, no .legacyrc in the project:"
for n in 1 2 3; do
  echo "vfox env -s bash, run $n"
  streams vfox env -s bash
done
echo "with a .legacyrc in the project:"
echo 1.0.0 >.legacyrc
for n in 4 5; do
  echo "vfox env -s bash, run $n"
  streams vfox env -s bash
done
