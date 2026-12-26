#!/usr/bin/env bash
# Does `vfox link --detect kotlin` find the REAL Homebrew keg of Kotlin? The runner image has a Kotlin compiler in /usr/share/kotlinc, which has the
# same version as the keg, and `vfox link --detect` lists one path per version, so that copy is moved away first: the keg is then the only
# candidate on the machine. First with the plugin at HEAD of version-fox/vfox-kotlin, then with fix-detect.patch applied to it.
set -u
strip() { sed -E 's/\x1b\[[0-9;?]*[A-Za-z]//g' | tr -d '\r'; }
say() { printf '\n##### %s\n' "$*"; }

say "runner $VERIFY_OS"
vfox --version
repo="$VERIFY_REPOS/vfox-kotlin"
printf 'vfox-kotlin at %s\n' "$(git -C "$repo" rev-parse --short HEAD)"
git -C "$repo" archive --format=zip -o "$RUNNER_TEMP/kotlin-head.zip" HEAD
fixed="$RUNNER_TEMP/kotlin-fixed"
cp -R "$repo" "$fixed"
git -C "$fixed" apply "$VERIFY_JOB/fix-detect.patch" && echo "patch applied"
git -C "$fixed" -c user.email=ci@example.invalid -c user.name=ci commit -q -am "suggested fix"
git -C "$fixed" archive --format=zip -o "$RUNNER_TEMP/kotlin-fixed.zip" HEAD

say "Kotlin compilers on the machine before the install"
find / -name kotlinc -type f 2>/dev/null | grep -v '^/proc' | sort
sudo mv /usr/share/kotlinc /usr/share/kotlinc.moved-away && echo "moved /usr/share/kotlinc away"
find / -name kotlinc -type f 2>/dev/null | grep -v '^/proc' | sort | sed 's/^/left: /'

say "brew install kotlin"
export HOMEBREW_NO_AUTO_UPDATE=1 HOMEBREW_NO_INSTALL_CLEANUP=1 HOMEBREW_NO_ENV_HINTS=1 HOMEBREW_NO_ANALYTICS=1
for b in /*/linuxbrew/.linuxbrew/bin/brew /opt/homebrew/bin/brew /usr/local/bin/brew; do [ -x "$b" ] && eval "$("$b" shellenv)" && break; done
bp=$(brew --prefix); echo "brew prefix: $bp"
brew install kotlin 2>&1 | strip | tail -n 3
echo "--- keg $bp/opt/kotlin"
ls "$bp/opt/kotlin" | tr '\n' ' '; echo
echo "bin:"; ls "$bp/opt/kotlin/bin" | tr '\n' ' '; echo
echo "libexec:"; ls "$bp/opt/kotlin/libexec" | tr '\n' ' '; echo
echo "libexec/bin:"; ls "$bp/opt/kotlin/libexec/bin" | tr '\n' ' '; echo
cat "$bp/opt/kotlin/libexec/build.txt"
echo "--- the keg's compiler runs:"
"$bp/opt/kotlin/bin/kotlinc" -version 2>&1 | strip | tail -n 1

for which in head fixed; do
  say "vfox link --detect kotlin: plugin $which"
  rm -rf "$HOME/.vfox/plugin/kotlin"
  vfox add kotlin --source "$RUNNER_TEMP/kotlin-$which.zip" 2>&1 | strip | tail -n 1
  printf 'compiler_home in the loaded detect_kotlin.lua: %s\n' "$(grep -c 'compiler_home' "$HOME/.vfox/plugin/kotlin/lib/detect_kotlin.lua")"
  vfox link --detect kotlin 2>&1 | strip | sed "s#$HOME#~#g" | grep -v '^Use the -y'
done
echo done
