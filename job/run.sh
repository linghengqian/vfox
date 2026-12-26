#!/usr/bin/env bash
# Kotlin PreInstall of 2.0.0 (linux/amd64) while the Kotlin/Native archive or its .sha256 answers with a transient failure.
# HTTP is mocked by the plugin test harness; every request and answer is printed. No network is needed.
set -u
strip() { sed -E 's/\x1b\[[0-9;?]*[A-Za-z]//g' | tr -d '\r'; }
export HOME="$RUNNER_TEMP/home"; mkdir -p "$HOME"
vfox --version
printf 'vfox-kotlin at %s\n' "$(git -C "$VERIFY_REPOS/vfox-kotlin" rev-parse --short HEAD)"
rm -rf "$RUNNER_TEMP/t"; cp -R "$VERIFY_REPOS/vfox-kotlin" "$RUNNER_TEMP/t"
cp "$VERIFY_JOB/lua/zz_native_transient_test.lua" "$RUNNER_TEMP/t/tests/"
vfox plugin test --file tests/zz_native_transient_test.lua "$RUNNER_TEMP/t" 2>&1 | strip | tail -n 60
echo done
