# A vfox home whose path has Chinese characters and a space (a Chinese Windows user name is normal): install, run, compile.
set -u
WORK="$RUNNER_TEMP/work"; mkdir -p "$WORK"
case "$VERIFY_OS" in windows*) EXE=.exe ;; *) EXE="" ;; esac
winpath() { if command -v cygpath >/dev/null 2>&1; then cygpath -w "$1"; else echo "$1"; fi; }
echo "runner: $VERIFY_OS $(uname -sm)"
vfox --version
git -C "$VERIFY_REPOS/vfox-clang" log -1 --format='vfox-clang HEAD is %h %s' | cut -c1-90
git -C "$VERIFY_REPOS/vfox-clang" archive --format=zip -o "$WORK/orig.zip" HEAD

U="$WORK/用户 目录"; mkdir -p "$U"
export VFOX_HOME; VFOX_HOME="$(winpath "$U")"
echo "VFOX_HOME is a path with Chinese characters and a space"
vfox add clang --source "$WORK/orig.zip" 2>&1 | grep -iE 'success|error|fail' | head -3
echo "=== vfox install clang@latest"
vfox install --yes clang@latest 2>&1 | tr '\r' '\n' | grep -v 'Downloading\.\.\.' | sed 's/\x1b\[[0-9;]*m//g' | grep -v '^[[:space:]]*$' | cut -c1-300 | tail -12
echo "exit status: ${PIPESTATUS[0]}"
V=$(vfox list clang 2>&1 | sed 's/\x1b\[[0-9;]*m//g' | grep -oE '[0-9]+\.[0-9]+\.[0-9]+' | head -1)
echo "installed version: ${V:-none}"
[ -z "$V" ] && exit 0
echo "--- clang --version through vfox exec"
vfox exec "clang@$V" -- clang --version 2>&1 | head -2
echo "--- compile a file with a Chinese name in a Chinese directory"
mkdir -p "$WORK/源码" && cd "$WORK/源码"
printf '#include <stdio.h>\nint main(void) { puts("你好 from C"); return 0; }\n' > 你好.c
vfox exec "clang@$V" -- clang 你好.c -o 你好$EXE 2>&1 | head -5
"./你好$EXE" 2>&1 | head -2
echo "--- the trampoline configuration keeps the path"
cat "$U"/cache/clang/v-*/clang-*/bin/trampoline_configuration/clang.json 2>&1 | head -3 | cut -c1-220
