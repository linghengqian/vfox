#!/usr/bin/env bash
# probe for version-fox/vfox#1055: `vfox use -p` rewrites a .vfox.toml tool entry that has attributes as a plain version string
. "${PROBE_LIB:?run this through probe/run-probes.sh}"
# One stream, so that the lines of stdout and stderr keep the order in which vfox wrote them; no colour codes.
exec 2>&1
export NO_COLOR=1
newcase attrs

# The plugin of the issue (alpha.lua) runs `mkdir -p` and `chmod`, so it cannot be installed on Windows. The probe takes
# the fake plugin of the library instead: the same name, the same two versions and the same hooks, with a Windows
# branch in PostInstall. The bug does not depend on what PostInstall does.
fakeplugin alpha 1.0.0 1.1.0
cp "$CASE/alpha.lua" ./alpha.lua

# `vfox use` needs an activated shell.
activate

section "setup: add the plugin and install both versions"
show vfox add --source ./alpha.lua
show vfox install -y alpha@1.0.0
show vfox install -y alpha@1.1.0

# The three .vfox.toml files of "To reproduce", written as the issue shows them.
write_first() {
  cat >.vfox.toml <<'TOML'
# pinned by the team
[tools]
alpha = { version = "1.0.0", vendor = "acme" } # vendor: see the build guide
other = "2.0"
TOML
}

section "the project file, as the user wrote it"
write_first
show cat .vfox.toml

section "the same version, selected again"
show vfox use -p alpha@1.0.0
show cat .vfox.toml

section "the table form is read, and written by vfox itself for --unlink"
cat >.vfox.toml <<'TOML'
[tools]
alpha = { version = "1.0.0", vendor = "acme" }
TOML
show vfox use -p --unlink alpha@1.0.0
show cat .vfox.toml

section "a table without a version"
cat >.vfox.toml <<'TOML'
[tools]
alpha = { vendor = "acme" }
TOML
show vfox current alpha

# Not in the issue: the other places that write the entry of the SDK being selected.
section "also: another version of the same SDK"
write_first
show vfox use -p alpha@1.1.0
show cat .vfox.toml

section "also: the system version (useSystem writes the entry as well)"
write_first
show vfox use -p alpha@system
show cat .vfox.toml
