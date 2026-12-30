echo "######## REPRO BEGIN"
bash repro.sh
echo "######## REPRO END"
echo "######## suggested fix"
export HOME="$(mktemp -d)"
[ "$VERIFY_OS" = windows-latest ] && { export VFOX_HOME="$(cygpath -w "$RUNNER_TEMP/vh-fix")"; mkdir -p "$VFOX_HOME"; }
cd "$HOME" || exit 1
git clone --quiet https://github.com/version-fox/vfox-clang.git
perl -pi -e 's/^(\s*)version = version,$/$1version = version,\n$1note = version,/' vfox-clang/hooks/pre_install.lua
perl -pi -e 's/pixi\.install\(sdkInfo\.path, sdkInfo\.version\)/pixi.install(sdkInfo.path, sdkInfo.note or sdkInfo.version)/' vfox-clang/hooks/post_install.lua
git -C vfox-clang diff
sha=$(git -C vfox-clang -c user.name=x -c user.email=x@example.invalid stash create)
z="$HOME/p.zip"; [ "$VERIFY_OS" = windows-latest ] && z="$(cygpath -w "$HOME")\\p.zip"
git -C vfox-clang archive --format=zip -o "$z" "$sha"
vfox add --source "$z" clang >/dev/null
run() { "$@" 2>&1 | tr '\r' '\n' | grep -v '%'; echo "exit status: ${PIPESTATUS[0]}"; }
echo "== install as mycopy";  run vfox install --yes clang@18.1.8 --as mycopy
run vfox exec clang@mycopy -- clang --version
echo "== plain install";      run vfox install --yes clang@18.1.8
run vfox exec clang@18.1.8 -- clang --version
echo "== reinstall the copy"; run vfox install --yes --reinstall clang@mycopy
run vfox exec clang@mycopy -- clang --version
