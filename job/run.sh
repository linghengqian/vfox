# `vfox link --detect clang` on real macOS runners, with Homebrew's llvm.
set -u
export HOME="$RUNNER_TEMP/home"; mkdir -p "$HOME"
WORK="$RUNNER_TEMP/work"; mkdir -p "$WORK"
echo "runner: $VERIFY_OS $(uname -sm)"
vfox --version
git -C "$VERIFY_REPOS/vfox-clang" log -1 --format='vfox-clang HEAD is %h %s' | cut -c1-90
git -C "$VERIFY_REPOS/vfox-clang" archive --format=zip -o "$WORK/p.zip" HEAD
vfox add clang --source "$WORK/p.zip" 2>&1 | grep -iE 'success|error|fail' | head -3

echo "=== what the runner image has"
ls /opt/homebrew/opt /usr/local/opt 2>/dev/null | grep -i llvm || echo "(no llvm formula linked in the Homebrew opt directories)"
brew list --versions 2>/dev/null | grep -i llvm || echo "(brew list shows no llvm)"
/usr/bin/clang --version 2>&1 | head -1
if ! ls /opt/homebrew/opt /usr/local/opt 2>/dev/null | grep -qi '^llvm'; then
  echo "=== brew install llvm@18"
  HOMEBREW_NO_AUTO_UPDATE=1 HOMEBREW_NO_INSTALL_CLEANUP=1 brew install llvm@18 2>&1 | tail -3
  ls /opt/homebrew/opt /usr/local/opt 2>/dev/null | grep -i llvm
fi

echo "=== vfox link --detect clang (no --yes, no terminal)"
vfox link --detect clang </dev/null 2>&1 | head -30
echo "=== vfox link --detect clang --yes"
vfox link --detect clang --yes 2>&1 | head -30
echo "--- vfox list clang"
vfox list clang 2>&1 | head -20
echo "--- second run"
vfox link --detect clang --yes 2>&1 | tail -4

echo "=== use each linked version"
mkdir -p "$WORK/w" && cd "$WORK/w"
printf '#include <stdio.h>\nint main(void) { puts("hello from C"); return 0; }\n' > hello.c
printf '#include <iostream>\nint main() { std::cout << "hello from C++\\n"; return 0; }\n' > hello.cpp
for v in $(vfox list clang 2>&1 | grep -oE '[0-9]+\.[0-9]+\.[0-9]+' | sort -u | head -3); do
  echo "--- clang@$v"
  vfox exec "clang@$v" -- clang --version 2>&1 | head -2
  vfox exec "clang@$v" -- clang++ --version 2>&1 | head -1
  vfox exec "clang@$v" -- clang hello.c -o "hello_c_$v" 2>&1 | head -4; "./hello_c_$v" 2>&1 | head -1
  vfox exec "clang@$v" -- clang++ hello.cpp -o "hello_cpp_$v" 2>&1 | head -4; "./hello_cpp_$v" 2>&1 | head -1
done
v=$(vfox list clang 2>&1 | grep -oE '[0-9]+\.[0-9]+\.[0-9]+' | head -1)
echo "=== uninstall of a linked version: clang@$v"
vfox uninstall "clang@$v" 2>&1 | tail -3
