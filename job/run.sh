#!/usr/bin/env bash
# Real runners. Checks the two suggested fixes of vfox-maven, each applied to a clone of the plugin at HEAD:
#  (1) m2-home.patch    EnvKeys also exports M2_HOME and MAVEN_HOME, so a stale M2_HOME no longer wins
#  (2) old-layout.patch the releases that only archive.apache.org/dist/maven/binaries/ has can be listed and installed
# The patched plugin is committed in the clone and packed with `git archive` (Git Bash on Windows has no `zip`).
set -u
plain() { perl -pe 's/\e\[[0-9;?]*[A-Za-z]//g; s/\r$//'; }
echo "runner: $VERIFY_OS ($RUNNER_OS $RUNNER_ARCH)"
vfox --version | plain
pack() { # NAME [PATCH]: $RUNNER_TEMP/NAME.zip from a clone of the plugin, with PATCH applied when given
  rm -rf "$RUNNER_TEMP/clone-$1"; git clone --quiet "$VERIFY_REPOS/vfox-maven" "$RUNNER_TEMP/clone-$1" || return 1
  if [ $# -gt 1 ]; then
    git -C "$RUNNER_TEMP/clone-$1" apply "$VERIFY_JOB/$2" || return 1
    git -C "$RUNNER_TEMP/clone-$1" -c user.name=t -c user.email=t@example.invalid commit -qam "$1" || return 1
    echo "patch $2 applied: $(git -C "$RUNNER_TEMP/clone-$1" show --stat --format= HEAD | tail -1)"
  fi
  git -C "$RUNNER_TEMP/clone-$1" archive --format=zip -o "$RUNNER_TEMP/$1.zip" HEAD
}
new_home() { # NAME: a fresh HOME with the plugin ZIP added
  export HOME="$RUNNER_TEMP/home-$1"; rm -rf "$HOME"; mkdir -p "$HOME"
  if [ "$RUNNER_OS" = Windows ]; then export USERPROFILE="$(cygpath -w "$HOME")"; fi
  unset VFOX_HOME __VFOX_PID __VFOX_SHELL M2_HOME MAVEN_HOME
  vfox add --source "$RUNNER_TEMP/$2.zip" maven 2>&1 | plain | tail -1
}
tilde() { sed "s#$HOME#~#g; s#D:.a._temp.home-[a-z0-9]*#~#g" | cut -c1-170; }

VERS="2.0.11 2.2.1 3.0.5 3.2.5 3.3.9 3.5.4 3.9.9"
stale() { # runs mvn -v of each release while M2_HOME names the 3.9.9 install; only the lines that name the Maven that ran
  S="$HOME/.vfox/cache/maven/v-3.9.9/maven-3.9.9"; [ "$RUNNER_OS" = Windows ] && S="$(cygpath -w "$S")"
  for v in $VERS; do
    echo "-- maven $v selected, M2_HOME=<the 3.9.9 install>"
    M2_HOME="$S" vfox exec "maven@$v" -- mvn -v 2>&1 | plain | grep -E '^Apache Maven|^Maven home|rror|ERROR|invalid' | head -3 | tilde
  done
}
pack plain; pack m2fix m2-home.patch
echo; echo "######## 1a. the plugin as it is (HEAD)"
new_home m2plain plain
for v in $VERS; do vfox install -y "maven@$v" 2>&1 | plain | grep -E 'rror|fail'; done
stale
echo; echo "######## 1b. the plugin with m2-home.patch"
new_home m2fix m2fix
for v in $VERS; do vfox install -y "maven@$v" 2>&1 | plain | grep -E 'rror|fail'; done
stale
echo "-- the variables inside a patched install (M2_HOME stale, release 3.3.9 selected)"
M2_HOME="$S" vfox exec maven@3.3.9 -- sh -c 'echo "M2_HOME=$M2_HOME"; echo "MAVEN_HOME=$MAVEN_HOME"' 2>&1 | plain | tilde

echo; echo "######## 2. old-layout.patch: list, install and run the releases that only the flat directory has"
pack flat old-layout.patch
new_home flat flat
echo "listed with the patch: $(vfox search maven --no-cache </dev/null 2>&1 | plain | grep -c -E '^ *- *[0-9]')"
if [ "$RUNNER_OS" = Windows ]; then FLAT="2.0.9 2.1.0 3.0-beta-1 3.0.3 1.0.2"; else
FLAT="2.0.8 2.0.9 2.0.10 2.1.0-M1 2.1.0 2.2.0 3.0-alpha-2 3.0-alpha-3 3.0-alpha-4 3.0-alpha-5 3.0-alpha-6 3.0-alpha-7 3.0-beta-1 3.0-beta-2 3.0-beta-3 3.0 3.0.1 3.0.2 3.0.3 1.0 1.0-beta-5 1.0-beta-6 1.0-beta-7 1.0-beta-8 1.0-beta-9 1.0-beta-10 1.0-rc1 1.0-rc2 1.0-rc3 1.0-rc4 1.0.1 1.0.2 1.1-beta-1 1.1-beta-2 1.1-beta-3 1.1-RC1"; fi
J8="${JAVA_HOME_8_X64:-$JAVA_HOME}"
printf '%-12s %-9s %-6s %-46s | %s\n' release install mode "mvn -v on the default JDK" "mvn -v on JDK 8"
for v in $FLAT; do
  res=$(vfox install -y "maven@$v" 2>&1 | plain | grep -E 'success|rror|checksum file' | head -1)
  case "$res" in *success*) res=ok;; *) res=FAILED;; esac
  case $v in 1.*) cmd=maven;; *) cmd=mvn;; esac
  dir=$(ls -d "$HOME/.vfox/cache/maven/v-$v/"*/ 2>/dev/null | head -1)
  mode=$(stat -c %a "${dir}bin/$cmd" 2>/dev/null || echo -)
  if [ "$res" = ok ]; then
    a=$(vfox exec "maven@$v" -- $cmd -v 2>&1 | plain | grep -v -E '^WARNING|^$' | head -1 | cut -c1-44)
    b=$(JAVA_HOME="$J8" vfox exec "maven@$v" -- $cmd -v 2>&1 | plain | grep -v -E '^WARNING|^$' | head -1 | cut -c1-60)
  else a="-"; b="-"; fi
  printf '%-12s %-9s %-6s %-46s | %s\n' "$v" "$res" "$mode" "$a" "$b"
done
echo done
