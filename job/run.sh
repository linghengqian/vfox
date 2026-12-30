if ! command -v timeout >/dev/null; then timeout() { local t=$1; shift; perl -e 'alarm shift; exec @ARGV' "$t" "$@"; }; fi
export VFOX_HOME="$RUNNER_TEMP/vh"; mkdir -p "$VFOX_HOME" "$RUNNER_TEMP/zips"
[ "$VERIFY_OS" = windows-latest ] && export VFOX_HOME="$(cygpath -w "$VFOX_HOME")"
vfox --version
SUM=""
add() { git -C "$VERIFY_REPOS/vfox-$1" archive --format=zip -o "$RUNNER_TEMP/zips/$1.zip" HEAD
  vfox add --source "$(cd "$RUNNER_TEMP/zips" && { pwd -W 2>/dev/null || pwd; })/$1.zip" "$1" >/dev/null 2>&1 || echo "add $1 failed"; }
# one <plugin> <version> <command...>
one() { p=$1; v=$2; shift 2
  echo; echo "######## $p@$v --as mycopy"
  add "$p"
  timeout 600 vfox install --yes "$p@$v" --as mycopy 2>&1 | tr '\r' '\n' | grep -v '%' | tail -15; r=${PIPESTATUS[0]}
  echo "install exit=$r"
  if [ "$r" = 0 ]; then
    timeout 200 vfox exec "$p@mycopy" -- "$@" 2>&1 | head -6; r2=${PIPESTATUS[0]}
    echo "exec exit=$r2"
  else r2=-; fi
  SUM="$SUM
$p@$v install=$r exec=$r2"
}


add dotnet; vfox search dotnet 2>&1 | head -6
dv=$(vfox search dotnet 2>/dev/null | grep -oE ' - [0-9]+\.[0-9]+\.[0-9]+' | head -1 | cut -c4-); echo "dotnet version: $dv"
case $VERIFY_OS in
macos-*)
  one clang 18.1.8 clang --version
  for x in "cmake 3.31.2 cmake --version" "dart 3.6.0 dart --version" "deno 2.1.4 deno --version" "golang 1.23.4 go version" "gradle 8.12 gradle --version" "groovy 4.0.24 groovy --version" "java 21 java -version" "kotlin 2.1.0 kotlinc -version" "maven 3.9.9 mvn --version" "nodejs 22.12.0 node --version" "scala 3.6.2 scala version" "zig 0.13.0 zig version" "etcd 3.5.17 etcd --version" "python 3.12.8 python --version" "flutter 3.27.1 flutter --version"; do one $x; done
  one dotnet "$dv" dotnet --list-sdks
  export USE_PREBUILT_OTP=1
  one erlang 27.2 erl -noshell -eval 'halt().'
  timeout 600 vfox install --yes erlang@27.2 2>&1 | tail -3
  add elixir
  echo "######## elixir@1.18.1 --as mycopy"
  timeout 900 vfox exec erlang@27.2 -- "$(command -v vfox)" install --yes elixir@1.18.1 --as mycopy 2>&1 | tail -6; r=${PIPESTATUS[0]}; echo "install exit=$r"
  vfox exec erlang@27.2 elixir@mycopy -- elixir --version 2>&1 | head -6
  SUM="$SUM
elixir@1.18.1 install=$r" ;;
windows-latest)
  one dotnet "$dv" dotnet --list-sdks
  mkdir -p "$RUNNER_TEMP/src"; S=$(cygpath -u "$RUNNER_TEMP/src")
  git -C "$VERIFY_REPOS/vfox-clang" archive HEAD | tar -x -C "$S"; cd "$S"
  sed -i 's/^        version = version,/        version = version,\n        note = version,/' hooks/pre_install.lua
  sed -i 's/pixi.install(sdkInfo.path, sdkInfo.version)/pixi.install(sdkInfo.path, sdkInfo.note or sdkInfo.version)/' hooks/post_install.lua
  grep -n note hooks/*.lua
  7z a -tzip "$(cygpath -w "$RUNNER_TEMP/zips/fixed.zip")" . >/dev/null
  vfox add --source "$(cygpath -w "$RUNNER_TEMP/zips/fixed.zip")" clang 2>&1 | tail -2
  vfox install --yes clang@18.1.8 --as mycopy 2>&1 | tail -4; echo "patched install exit=${PIPESTATUS[0]}"
  vfox exec clang@mycopy -- clang --version 2>&1 | head -3 ;;
esac
echo; echo "######## SUMMARY $VERIFY_OS$SUM"
