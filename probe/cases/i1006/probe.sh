#!/usr/bin/env bash
# probe for version-fox/vfox#1006: uninstall and install --reinstall cannot delete a version that contains read-only directories
# platforms: linux macos
# The bug needs Unix permission semantics: a file in a directory without write permission cannot be unlinked.
. "${PROBE_LIB:?run this through probe/run-probes.sh}"

# Root is not stopped by permission bits, so the bug cannot show.
if [ "$(id -u)" = 0 ]; then
  echo "note: running as root, which ignores the read-only directories; the bug does not show"
fi

# Same sort order and no colours on every platform; home directory shown as ~.
LC_ALL=C
export LC_ALL
ESC=$(printf '\033')
norm() { sed -e "s/${ESC}\[[0-9;]*m//g" -e "s|/private$HOME|~|g" -e "s|$HOME|~|g"; }
run() { show "$@" 2>&1 | norm; }
left() { ls -A "$HOME/.vfox/cache/alpha" 2>&1 | norm; }

# The test plugin of the issue (alpha.lua), as the issue shows it.
alpha_plugin() {
  cat >alpha.lua <<'EOF'
PLUGIN = {name="alpha", version="0.0.1", description="demo", author="demo", minRuntimeVersion="0.0.0"}
function PLUGIN:Available(ctx) return {{version="1.0.0"}, {version="1.1.0"}, {version="2.0.0"}} end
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
EOF
}

# The first four lines of "To reproduce", which create what `go mod download` leaves, for version $1.
go_cache() {
  RT=~/.vfox/cache/alpha/v-$1/alpha-$1
  mkdir -p $RT/packages/pkg/mod/example.com/dep@v1.0.0
  echo 'package dep' > $RT/packages/pkg/mod/example.com/dep@v1.0.0/dep.go
  chmod -R a-w $RT/packages/pkg/mod   # directories 0555, files 0444, as Go leaves them
}

newcase uninstall
alpha_plugin
section "setup: alpha 1.0.0 and 2.0.0 installed"
vfox add --source ./alpha.lua >/dev/null 2>&1
vfox install -y alpha@1.0.0 alpha@2.0.0 >/dev/null 2>&1
run vfox list alpha
go_cache 1.0.0
go_cache 2.0.0
echo "modes of the module directory and its file in 1.0.0:"
ls -ld "$HOME/.vfox/cache/alpha/v-1.0.0/alpha-1.0.0/packages/pkg/mod/example.com/dep@v1.0.0" | cut -c1-10
ls -l "$HOME/.vfox/cache/alpha/v-1.0.0/alpha-1.0.0/packages/pkg/mod/example.com/dep@v1.0.0/dep.go" | cut -c1-10

section "(a) uninstall alpha@1.0.0"
run vfox uninstall alpha@1.0.0
section "(a) do what the message says: uninstall again"
run vfox uninstall alpha@1.0.0
section "(a) what is left in the install root"
left

section "(b) reinstall alpha@2.0.0 (documented use: replace a version with a fresh copy)"
run vfox install -y --reinstall alpha@2.0.0
echo "--- what is left of alpha@2.0.0"
left
find "$HOME/.vfox/cache/alpha/v-2.0.0" | sort | norm
run vfox list alpha
echo "--- try to recover with vfox"
run vfox install -y alpha@2.0.0
run vfox uninstall alpha@2.0.0

section "(c) beyond the issue: after chmod -R u+w on the install root, vfox finishes the job"
chmod -R u+w "$HOME/.vfox/cache"
run vfox uninstall alpha@1.0.0
run vfox install -y alpha@2.0.0
left
run vfox list alpha
chmod -R u+w "$CASE" 2>/dev/null

newcase remove
alpha_plugin
section "(d) beyond the issue: vfox remove alpha, which deletes the whole SDK directory the same way"
vfox add --source ./alpha.lua >/dev/null 2>&1
vfox install -y alpha@1.0.0 >/dev/null 2>&1
go_cache 1.0.0
run vfox remove -y alpha
echo "--- plugin directory and install root afterwards"
ls -A "$HOME/.vfox/plugin" 2>&1 | norm
left
# Leave nothing read-only behind, so that the next newcase can delete the directories.
chmod -R u+w "$CASE" 2>/dev/null
