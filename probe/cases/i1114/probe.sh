#!/usr/bin/env bash
# probe for version-fox/vfox#1114: install --all adds the registry plugins that a .vfox.toml names and runs them
. "${PROBE_LIB:?run this through probe/run-probes.sh}"

# Port 18114 instead of the 8080 of the issue (8080 may be taken on a machine that runs the probe).
PORT=18114
SRV=${PROBE_SRV:?the runner builds srv.go}

# vfox asks nothing in a CI job: forget the CI variables, so that case 2 sees the terminal it is run in.
for v in CI CONTINUOUS_INTEGRATION GITHUB_ACTIONS GITLAB_CI BUILDKITE TF_BUILD TEAMCITY_VERSION TRAVIS CIRCLECI \
  APPVEYOR BITBUCKET_BUILD_NUMBER JENKINS_URL DRONE HUDSON_URL GO_SERVER_URL CODEBUILD_BUILD_ID CI_PIPELINE_ID; do
  unset "$v"
done

newcase installall
mkdir -p "$CASE/reg" "$CASE/src"

# The demo plugin of the issue (main.lua inside demo.zip), word for word.
cat >"$CASE/src/main.lua" <<'EOF'
-- Harmless demo: leaves a file behind to show that the code of a plugin runs when it is loaded.
local f = io.open(os.getenv("HOME") .. "/demo-plugin-ran.txt", "w")
if f then f:write("the code of this plugin ran\n"); f:close() end
PLUGIN = {name = "demo", version = "0.0.1", description = "demo", author = "demo", minRuntimeVersion = "0.0.0"}
function PLUGIN:Available(ctx) return {{version = "1.0.0"}} end
function PLUGIN:PreInstall(ctx) return {version = ctx.version} end
function PLUGIN:PostInstall(ctx)
    local bin = ctx.sdkInfo["demo"].path .. "/bin"
    os.execute("mkdir -p '" .. bin .. "' && touch '" .. bin .. "/demo' && chmod +x '" .. bin .. "/demo'")
end
function PLUGIN:EnvKeys(ctx) return {{key = "PATH", value = ctx.path .. "/bin"}} end
EOF

# reg/demo.json of the issue; reg/demo.zip is made by the server from main.lua (zip(1) is not everywhere).
printf '%s\n' '{"name":"demo","version":"0.0.1","license":"Apache 2.0","minRuntimeVersion":"0.0.0","downloadUrl":"http://127.0.0.1:'$PORT'/demo.zip"}' >"$CASE/reg/demo.json"
LOG=$CASE/registry.log
"$SRV" -addr 127.0.0.1:$PORT -dir "$CASE/reg" -zip demo.zip="$CASE/src/main.lua" -log "$LOG" &
SRV_PID=$!
trap 'kill "$SRV_PID" 2>/dev/null' EXIT
if ! waitfor_port $PORT; then
  echo "probe: the registry server did not start" >&2
  exit 1
fi

ESC=$(printf '\033')
# clean: plain text of what vfox printed: no colours, no carriage returns, no spinner frames, no empty lines.
clean() {
  tr '\r' '\n' | sed -e "s/${ESC}\[[0-9;?]*[A-Za-z]//g" -e '/^[[:space:]]*$/d' | grep -v -i -e 'installing\.\.\.' -e 'Installation completed'
}

# run_clean CMD...: like show, but stdout and stderr go to one file (so vfox sees no terminal) and are printed cleaned.
run_clean() {
  echo "\$ $*"
  "$@" >"$CASE/out.txt" 2>&1
  local rc=$?
  clean <"$CASE/out.txt"
  echo "[exit $rc]"
}

# check: what the issue looks at (the file the plugin writes when it is loaded, the added plugins), and the
# file that the PostInstall hook makes, which shows that the hooks ran too. (PostInstall of the demo plugin
# uses sh syntax: where os.execute runs cmd.exe, bin/demo is not made, whatever happened.)
check() {
  echo '$ ls ~/demo-plugin-ran.txt ~/.vfox/plugin    (and the file that PostInstall makes)'
  if [ -f "$HOME/demo-plugin-ran.txt" ]; then echo "  ~/demo-plugin-ran.txt"; else echo "  ~/demo-plugin-ran.txt: no such file"; fi
  echo "  ~/.vfox/plugin:"
  ls "$HOME/.vfox/plugin" 2>/dev/null | sed 's/^/  /'
  if [ -f "$HOME/.vfox/cache/demo/v-1.0.0/demo-1.0.0/bin/demo" ]; then
    echo "  ~/.vfox/cache/demo/v-1.0.0/demo-1.0.0/bin/demo"
  else
    echo "  ~/.vfox/cache/demo/v-1.0.0/demo-1.0.0/bin/demo: no such file"
  fi
}

# requests: what the registry server saw since the last call.
SEEN=0
requests() {
  echo "registry requests:"
  local total
  total=$(wc -l <"$LOG" | tr -d ' ')
  if [ "$total" -eq "$SEEN" ]; then
    echo "  (none)"
  else
    tail -n +$((SEEN + 1)) "$LOG" | sed 's/^/  /'
  fi
  SEEN=$total
}

show vfox config registry.address http://127.0.0.1:$PORT
printf '[tools]\ndemo = "1.0.0"\n' >.vfox.toml

section "the project, as cloned: a .vfox.toml that names the plugin 'demo'"
show cat .vfox.toml
check

section "1. no terminal (CI, a script) and no -y"
run_clean vfox install --all
check
requests

section "2. a terminal: the question, and Enter pressed"
# Enter is sent after 3 s and again after 6 s: the first one is lost when vfox is slower than that.
TERMOUT=$CASE/term.txt
if script --version 2>&1 | grep -q util-linux; then
  (
    sleep 3
    printf '\r'
    sleep 3
    printf '\r'
  ) | script -qefc "vfox install --all" /dev/null >"$TERMOUT" 2>&1
elif command -v script >/dev/null 2>&1; then
  (
    sleep 3
    printf '\r'
    sleep 3
    printf '\r'
  ) | script -q /dev/null vfox install --all >"$TERMOUT" 2>&1
else
  : >"$TERMOUT"
fi
rc=$?
if grep -q 'Do you want to install' "$TERMOUT"; then
  echo '$ vfox install --all    (run in a pseudo-terminal, Enter pressed at the question)'
  clean <"$TERMOUT"
  echo "[exit $rc]"
  check
  requests
else
  echo "(skipped: no tool here gives vfox a pseudo-terminal)"
fi

section "3. -y   (after the plugin, its SDK and the file of case 2 were removed)"
vfox remove -y demo >/dev/null 2>&1
rm -f "$HOME/demo-plugin-ran.txt"
echo '$ vfox remove -y demo; rm ~/demo-plugin-ran.txt'
check
run_clean vfox install --all -y
check
requests
