#!/usr/bin/env bash
# Real runners. (1) docs/versions.md "Release candidates": a release candidate installs by name and its checksum is verified.
# (2) Linux: `vfox link --detect gradle` and `vfox exec` for installs whose directories have spaces, quotes, &, parentheses,
#     ^, ! and a literal $USER in their names (the stand-in gradle launchers are executable this time).
set -u
plain() { perl -pe 's/\e\[[0-9;?]*[A-Za-z]//g; s/\r$//'; }
echo "runner: $VERIFY_OS ($RUNNER_OS $RUNNER_ARCH)"
vfox --version | plain
unset VFOX_HOME __VFOX_PID __VFOX_SHELL GRADLE_HOME
git -C "$VERIFY_REPOS/vfox-gradle" archive --format=zip -o "$RUNNER_TEMP/g.zip" HEAD
setup_home() { export HOME="$1"; mkdir -p "$HOME"; [ "$RUNNER_OS" = Windows ] && export USERPROFILE="$(cygpath -w "$HOME")"; vfox add --source "$RUNNER_TEMP/g.zip" gradle 2>&1 | plain | tail -1; }
echo "######## 1. release candidates install by name"
setup_home "$RUNNER_TEMP/home-rc"
vfox search gradle --no-cache </dev/null 2>&1 | plain | grep -c -E 'rc-|milestone' | sed 's/^/rc or milestone entries in the search: /'
for v in 9.0.0-rc-4 7.0-rc-2; do
  echo "-- vfox install -y gradle@$v"
  vfox install -y "gradle@$v" 2>&1 | plain | grep -E 'Verifying|success|rror|fail|no SHA' | sed "s#$HOME#~#g" | cut -c1-200
  vfox exec "gradle@$v" -- gradle --version 2>&1 | plain | grep -E '^Gradle|rror' | head -2
done
vfox list gradle 2>&1 | plain | head -5
if [ "$RUNNER_OS" = Linux ]; then
echo "######## 2. odd directory names (Linux)"
ODD="$RUNNER_TEMP/Jo & Zoe's (x86) \$USER ^up!"
mkdir -p "$ODD/gradle-home/bin" "$ODD/gradle-home/lib"
printf '#!/bin/sh\necho "stand-in: Gradle 8.14.3 started from $0"\n' > "$ODD/gradle-home/bin/gradle"; chmod +x "$ODD/gradle-home/bin/gradle"
: > "$ODD/gradle-home/bin/gradle.bat"; : > "$ODD/gradle-home/lib/gradle-launcher-8.14.3.jar"
setup_home "$RUNNER_TEMP/home-odd1"
echo "-- GRADLE_HOME=<dir with odd characters>/gradle-home"
GRADLE_HOME="$ODD/gradle-home" vfox link --detect --yes gradle 2>&1 | plain | sed "s#$RUNNER_TEMP#<tmp>#g" | head -6
vfox list gradle 2>&1 | plain | sed "s#$RUNNER_TEMP#<tmp>#g" | head -3
vfox exec gradle@8.14.3 -- gradle 2>&1 | plain | sed "s#$RUNNER_TEMP#<tmp>#g" | head -3
echo "-- an SDKMAN-style tree under a HOME with odd characters"
ODDHOME="$RUNNER_TEMP/Zoe's Home (1) & Co"; G="$ODDHOME/.sdkman/candidates/gradle/8.14.3"
mkdir -p "$G/bin" "$G/lib"; printf '#!/bin/sh\necho "stand-in: Gradle 8.14.3"\n' > "$G/bin/gradle"; chmod +x "$G/bin/gradle"; : > "$G/bin/gradle.bat"; : > "$G/lib/gradle-launcher-8.14.3.jar"
setup_home "$ODDHOME"
vfox link --detect --yes gradle 2>&1 | plain | sed "s#$RUNNER_TEMP#<tmp>#g" | head -5
vfox exec gradle@8.14.3 -- gradle 2>&1 | plain | sed "s#$RUNNER_TEMP#<tmp>#g" | head -3
fi
echo done
