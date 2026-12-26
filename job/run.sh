# `vfox install clang@latest` on a real Windows runner (a normal profile, full output) and on real macOS runners.
set -u
case "$VERIFY_OS" in
  windows*) EXE=.exe ;;
  *) export HOME="$RUNNER_TEMP/home"; mkdir -p "$HOME"; EXE="" ;;
esac
WORK="$RUNNER_TEMP/work"; mkdir -p "$WORK"
echo "runner: $VERIFY_OS $(uname -sm)"
vfox --version
git -C "$VERIFY_REPOS/vfox-clang" log -1 --format='vfox-clang HEAD is %h %s' | cut -c1-90
git -C "$VERIFY_REPOS/vfox-clang" archive --format=zip -o "$WORK/p.zip" HEAD
vfox add clang --source "$WORK/p.zip" 2>&1 | grep -iE 'success|error|fail' | head -3

echo "=== install clang@latest (full output)"
date +%T
vfox install --yes clang@latest 2>&1 | tr '\r' '\n' | grep -v 'Downloading\.\.\.' | cut -c1-300
echo "exit status: ${PIPESTATUS[0]}"
date +%T
V=$(vfox list clang 2>&1 | grep -oE '[0-9]+\.[0-9]+\.[0-9]+' | head -1)
echo "installed version: ${V:-none}"

if [ -z "$V" ] && [ "${VERIFY_OS#windows}" != "$VERIFY_OS" ]; then
  echo "=== the install failed: run pixi by hand with the same arguments"
  curl -fsSL -o "$WORK/pixi.zip" https://github.com/prefix-dev/pixi/releases/latest/download/pixi-x86_64-pc-windows-msvc.zip
  unzip -o -q "$WORK/pixi.zip" -d "$WORK/pixi"
  mkdir -p "$WORK/pixihome"
  PIXI_HOME="$(cygpath -w "$WORK/pixihome")" "$WORK/pixi/pixi.exe" --version
  PIXI_HOME="$(cygpath -w "$WORK/pixihome")" "$WORK/pixi/pixi.exe" global install -c conda-forge "clang=23.1.7" 2>&1 | tr '\r' '\n' | tail -25 | cut -c1-300
  echo "pixi exit status: ${PIPESTATUS[0]}"
  ls "$WORK/pixihome/bin" 2>&1 | head
  exit 0
fi

echo "=== where is clang on PATH under vfox exec"
CLANG_PATH=$(vfox exec "clang@$V" -- bash -c 'command -v clang' 2>&1 | tail -1)
echo "clang resolves to: $CLANG_PATH"
BIN=$(dirname "$CLANG_PATH"); INSTALL=$(dirname "$BIN")
echo "--- bin of the install (what vfox puts on PATH):"
ls -1 "$BIN" | head -40
for t in clang clang++ clang-cl clang-cpp clangd clang-format clang-tidy lld ld.lld lld-link llvm-ar cc c++ cpp; do
  if [ -e "$BIN/$t$EXE" ]; then echo "present: $t"; else echo "ABSENT:  $t"; fi
done

echo "=== versions through vfox exec"
vfox exec "clang@$V" -- clang --version 2>&1 | head -3
echo "--- clang++ --version"
vfox exec "clang@$V" -- clang++ --version 2>&1 | head -3
echo "--- which clang++ (outside the install?)"
vfox exec "clang@$V" -- bash -c 'command -v clang++ || echo "clang++: not found"'

echo "=== compile a C and a C++ program with what vfox put on PATH"
mkdir -p "$WORK/w" && cd "$WORK/w"
printf '#include <stdio.h>\nint main(void) { puts("hello from C"); return 0; }\n' > hello.c
printf '#include <iostream>\nint main() { std::cout << "hello from C++\\n"; return 0; }\n' > hello.cpp
echo "--- clang hello.c"
vfox exec "clang@$V" -- clang hello.c -o "hello_c$EXE" 2>&1 | head -8; "./hello_c$EXE" 2>&1 | head -2
echo "--- clang -x c++ hello.cpp"
vfox exec "clang@$V" -- clang -x c++ hello.cpp -o "hello_cpp2$EXE" 2>&1 | head -8; "./hello_cpp2$EXE" 2>&1 | head -2
if [ "$(uname -s)" = Darwin ]; then
  echo "--- clang hello.c with SDKROOT from xcrun"
  SDKROOT="$(xcrun --show-sdk-path)" vfox exec "clang@$V" -- clang hello.c -o hello_c_sdk 2>&1 | head -8; ./hello_c_sdk 2>&1 | head -2
  echo "SDKROOT in the environment of vfox exec: $(vfox exec "clang@$V" -- bash -c 'echo "${SDKROOT:-unset}"')"
fi

echo "=== move the install root with vfox migrate, then run clang again"
vfox migrate "$WORK/moved root" 2>&1 | tail -3
vfox exec "clang@$V" -- clang --version 2>&1 | head -4
echo "exit status after migrate: ${PIPESTATUS[0]}"

echo "=== uninstall"
vfox uninstall "clang@$V" 2>&1 | tail -2
ls -d "$WORK/moved root"/clang/* 2>&1 | head -3
