#!/usr/bin/env bash
# probe for version-fox/vfox#1002: `vfox uninstall <sdk>@` (empty version) uninstalls the version the project's .vfox.toml pins, and exits 0
. "${PROBE_LIB:?run this through probe/run-probes.sh}"
# One stream, so that the lines of stdout and stderr keep the order in which vfox wrote them; no colour codes.
exec 2>&1
export NO_COLOR=1
newcase empty-version

# The plugin of the issue (alpha.lua) runs `mkdir -p`, `chmod` and writes a sh script, so it cannot be installed on
# Windows. The probe takes the fake plugin of the library instead: the same name, the same hooks and the same three
# versions, with a Windows branch in PostInstall. The bug does not depend on what PostInstall does.
fakeplugin alpha 1.0.0 1.1.0 2.0.0
cp "$CASE/alpha.lua" ./alpha.lua

# `vfox use -p` needs an activated shell.
activate

section "To reproduce: add the plugin, install two versions, pin one of them in the project"
show vfox add --source ./alpha.lua
show vfox install -y alpha@1.0.0
show vfox install -y alpha@2.0.0
show vfox use -p alpha@1.0.0

section "project config"
echo '$ cat .vfox.toml'
cat .vfox.toml

section "installed"
show vfox list alpha

section "uninstall without the @ is refused"
show vfox uninstall alpha

OLD=""
section "uninstall \"alpha@\$OLD\" with OLD unset/empty"
show vfox uninstall "alpha@$OLD"

section "installed afterwards"
show vfox list alpha

section "same command in a project that pins nothing"
rm .vfox.toml
show vfox uninstall "alpha@$OLD"
show vfox list alpha
