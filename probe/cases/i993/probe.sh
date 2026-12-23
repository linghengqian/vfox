#!/usr/bin/env bash
# probe for version-fox/vfox#993: proxy, gitignore and legacyVersionFile of the shared config.yaml never reach any user
. "${PROBE_LIB:?run this through probe/run-probes.sh}"
# One stream, so that the lines of stdout and stderr keep their order; no colour codes.
exec 2>&1
export NO_COLOR=1
# A proxy from the environment would hide whether vfox uses the proxy of its own configuration.
unset HTTP_PROXY HTTPS_PROXY ALL_PROXY NO_PROXY http_proxy https_proxy all_proxy no_proxy

# winpath PATH: the path in the form the vfox binary understands (on Windows C:\...).
winpath() {
  if [ "$PROBE_OS" = windows ]; then cygpath -w "$1"; else printf '%s' "$1"; fi
}

# shared_issue DIR: the shared $VFOX_HOME/config.yaml of the issue, and VFOX_HOME pointing at it.
shared_issue() {
  mkdir -p "$1"
  cat >"$1/config.yaml" <<'YAML'
proxy:
  enable: true
  url: http://proxy.company.example:8080
gitignore:
  enable: false
legacyVersionFile:
  enable: false
  strategy: latest_installed
registry:
  address: https://registry.company.example
cache:
  availableHookDuration: 24h
YAML
  VFOX_HOME=$(winpath "$1")
  export VFOX_HOME
}

# keys KEY...: the merged value of each key, printed by the loop of "To reproduce" (trailing blanks removed).
keys() {
  for k in "$@"; do
    printf '%-34s %s\n' "$k" "$(vfox config $k)"
  done | sed 's/[[:space:]]*$//'
}

ISSUE_KEYS="proxy.enable proxy.url gitignore.enable legacyVersionFile.enable legacyVersionFile.strategy registry.address cache.availableHookDuration"

section "1. To reproduce: a shared config, and a user (fresh HOME) who has never run vfox before"
newcase user1
shared_issue "$PROBE_TMP/shared"
echo "\$VFOX_HOME/config.yaml:"
cat "$PROBE_TMP/shared/config.yaml"
echo
keys $ISSUE_KEYS

section "2. To reproduce: the lines of the file that vfox wrote itself on that first command"
echo "\$ grep -n -E '^(proxy|gitignore|legacyVersionFile|registry|cache):' ~/.vfox/config.yaml"
grep -n -E '^(proxy|gitignore|legacyVersionFile|registry|cache):' ~/.vfox/config.yaml
echo "[exit $?]"

section "3. To reproduce: the cache symptom (the built-in default 12h loses to the shared 24h, 13h wins)"
show vfox config cache.availableHookDuration 12h
show vfox config cache.availableHookDuration
show vfox config cache.availableHookDuration 13h
show vfox config cache.availableHookDuration

section "4. The same for a hand-written user file that never mentions the three sections"
newcase user2
shared_issue "$PROBE_TMP/shared"
mkdir -p "$HOME/.vfox"
cat >"$HOME/.vfox/config.yaml" <<'YAML'
registry:
  address: https://registry.user.example
YAML
keys proxy.enable proxy.url gitignore.enable legacyVersionFile.enable legacyVersionFile.strategy registry.address

section "5. Controls: the other sections of a shared file do reach a fresh user"
newcase user3
mkdir -p "$PROBE_TMP/shared-controls"
cat >"$PROBE_TMP/shared-controls/config.yaml" <<'YAML'
plugin:
  http:
    timeout: 45s
    downloadTimeout: 10m
registry:
  address: https://registry.company.example
cache:
  availableHookDuration: 24h
diagnostics:
  onUse: false
github:
  baseUrl: https://github.company.example
path:
  mode: legacy
aliases:
  java:
    j17: 17.0.9
YAML
VFOX_HOME=$(winpath "$PROBE_TMP/shared-controls")
export VFOX_HOME
echo "first command of the user:"
keys registry.address cache.availableHookDuration plugin.http.timeout plugin.http.downloadTimeout diagnostics.onUse github.baseUrl path.mode aliases.java.j17
echo "second command, with the file that vfox wrote:"
keys registry.address cache.availableHookDuration plugin.http.timeout plugin.http.downloadTimeout diagnostics.onUse github.baseUrl path.mode aliases.java.j17

section "6. Control: a section that the user's own file declares wins, also with default values (must stay as it is after a fix)"
newcase user4
shared_issue "$PROBE_TMP/shared"
mkdir -p "$HOME/.vfox"
cat >"$HOME/.vfox/config.yaml" <<'YAML'
proxy:
  enable: false
gitignore:
  enable: true
legacyVersionFile:
  enable: true
  strategy: specified
YAML
keys proxy.enable proxy.url gitignore.enable legacyVersionFile.enable legacyVersionFile.strategy

section "7. The file that vfox wrote on its first command, then the three sections removed with --unset"
newcase user5
shared_issue "$PROBE_TMP/shared"
vfox config proxy.enable >/dev/null
echo "before:"
keys proxy.enable gitignore.enable legacyVersionFile.enable
show vfox config --unset proxy
show vfox config --unset gitignore
show vfox config --unset legacyVersionFile
echo "after:"
keys proxy.enable proxy.url gitignore.enable legacyVersionFile.enable legacyVersionFile.strategy

section "8. A project .gitignore: does the shared gitignore.enable: false keep vfox away from it?"
newcase gitignore
mkdir -p "$PROBE_TMP/shared-gitignore"
printf 'gitignore:\n  enable: false\n' >"$PROBE_TMP/shared-gitignore/config.yaml"
VFOX_HOME=$(winpath "$PROBE_TMP/shared-gitignore")
export VFOX_HOME
fakeplugin fake 1.0.0
vfox add --source "$CASE/fake.lua" >/dev/null 2>&1
vfox install -y fake@1.0.0 >/dev/null 2>&1
printf 'build/\n' >.gitignore
activate
echo "shared config.yaml: gitignore.enable false; the project has a .gitignore with one line"
show vfox use -p fake@1.0.0
echo "\$ cat .gitignore"
cat .gitignore

section "9. A download: does it go through the proxy of the shared config?"
newcase download
# srv.go (next to this file) stands in for the company proxy: it prints "listening HOST:PORT", then one
# "request METHOD URL" line per request, answers 404 and exits by itself after 120 s.
"${PROBE_SRV:?the runner builds srv.go}" -addr 127.0.0.1:0 >"$CASE/srv.out" 2>&1 &
SRV_PID=$!
trap 'kill "$SRV_PID" 2>/dev/null' EXIT
ADDR=
i=0
while [ "$i" -lt 50 ]; do
  ADDR=$(sed -n 's/^listening //p' "$CASE/srv.out" 2>/dev/null | tr -d '\r')
  if [ -n "$ADDR" ]; then break; fi
  sleep 0.2 2>/dev/null || sleep 1
  i=$((i + 1))
done
if [ -z "$ADDR" ]; then
  echo "probe: the local stand-in for the proxy did not start"
  exit 2
fi
cat >"$CASE/dl.lua" <<'LUA'
PLUGIN = {name="dl", version="0.0.1", description="demo", author="demo", minRuntimeVersion="0.0.0"}
function PLUGIN:Available(ctx) return {{version="1.0.0"}} end
function PLUGIN:PreInstall(ctx) return {version=ctx.version, url="http://download.company.invalid/dl-1.0.0.tar.gz"} end
function PLUGIN:EnvKeys(ctx) return {{key="PATH", value=ctx.path .. "/bin"}} end
LUA
mkdir -p "$PROBE_TMP/shared-proxy"
printf 'proxy:\n  enable: true\n  url: http://%s\n' "$ADDR" >"$PROBE_TMP/shared-proxy/config.yaml"
VFOX_HOME=$(winpath "$PROBE_TMP/shared-proxy")
export VFOX_HOME
echo "shared config.yaml: proxy.enable true, proxy.url the stand-in for the company proxy"
vfox add --source "$CASE/dl.lua" >/dev/null 2>&1

echo "9a. a user who has never run vfox before (the file that vfox writes declares proxy):"
echo "\$ vfox install -y dl@1.0.0   (output not shown; the plugin names a URL at a host that does not exist)"
if vfox install -y dl@1.0.0 >"$CASE/install1.out" 2>&1; then echo "install: ok"; else echo "install: failed"; fi
N1=$(grep -c '^request ' "$CASE/srv.out")
if [ "$N1" -gt 0 ]; then echo "the download went through the proxy of the shared config: yes"; else echo "the download went through the proxy of the shared config: no"; fi

echo "9b. control, a user whose own file declares the proxy (written by hand):"
printf 'proxy:\n  enable: true\n  url: http://%s\n' "$ADDR" >"$HOME/.vfox/config.yaml"
echo "\$ vfox install -y dl@1.0.0   (output not shown)"
if vfox install -y dl@1.0.0 >"$CASE/install2.out" 2>&1; then echo "install: ok"; else echo "install: failed"; fi
N2=$(grep -c '^request ' "$CASE/srv.out")
if [ "$N2" -gt "$N1" ]; then echo "the download went through the proxy of the user's file: yes"; else echo "the download went through the proxy of the user's file: no"; fi
kill "$SRV_PID" 2>/dev/null
