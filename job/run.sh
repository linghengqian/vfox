#!/usr/bin/env bash
# vfox-python pull request 93 (issue 74) on macOS: what BSD find does with the permission tests, and the shebang repair of
# `vfox use` and `vfox install` with the plugin of main and the plugin of the head (real vfox 1.1.1).
echo "runner: $VERIFY_OS ($(uname -s) $(uname -m)) $(sw_vers 2> /dev/null | tr '\n' ' ')"
set -u
work=$(mktemp -d)
cd "$work"
unset VFOX_HOME VFOX_PYTHON_USE_UV_BUILD VFOX_PYTHON_MIRROR
mkdir home
export HOME="$work/home"
git config --global core.autocrlf false
repo="$VERIFY_REPOS/vfox-python"
git -C "$repo" fetch -q origin pull/93/head
base=$(git -C "$repo" rev-parse HEAD)
pr=$(git -C "$repo" rev-parse FETCH_HEAD)
echo "main $base"
echo "head $pr"
git -C "$repo" worktree add -q --detach "$work/base" "$base"
git -C "$repo" worktree add -q --detach "$work/pr" "$pr"
vfox --version
echo "bash on PATH: $(bash --version | head -1)"
echo "/bin/bash:    $(/bin/bash --version | head -1)"
echo "find is $(command -v find)"
find --version 2>&1 | head -1

echo; echo "##### 1. the find manual of this macOS, the lines about -perm"
MANPAGER=cat man find 2> /dev/null | col -b | sed -n '/-perm/,/^ *-print/p' | head -30

echo; echo "##### 2. BSD find with the permission tests on a bin directory: pip, pip3, python (755), notes.txt (644), grouponly (010), otheronly (001)"
mkdir -p "$work/bin"
for f in pip pip3 python; do printf '#!/bin/sh\n' > "$work/bin/$f"; chmod 755 "$work/bin/$f"; done
printf 'x\n' > "$work/bin/notes.txt"; chmod 644 "$work/bin/notes.txt"
printf 'x\n' > "$work/bin/grouponly"; chmod 010 "$work/bin/grouponly"
printf 'x\n' > "$work/bin/otheronly"; chmod 001 "$work/bin/otheronly"
for p in +111 /111 -100 -u+x -0100 +100 -111; do
    out=$(find "$work/bin" -type f -perm "$p" 2>&1); rc=$?
    printf '%-14s exit %s: %s\n' "-perm $p" "$rc" "$(printf '%s\n' "$out" | sed "s#$work/bin/##" | tr '\n' ' ')"
done

echo; echo "##### 3. vfox plugin test . on the head (macOS)"
out=$(cd "$work/pr" && vfox plugin test . 2>&1); rc=$?
printf '%s\n' "$out" | tr -d '\r' | grep -c '^PASS tests/' | sed 's/^/PASS lines for test files: /'
printf '%s\n' "$out" | tr -d '\r' | grep -E '^(FAIL|ERROR) |test files failed|test files passed' | tail -5
echo "exit $rc"

for who in base pr; do git -C "$work/$who" archive --format=zip -o "$work/$who.zip" HEAD; done

old_install() {
    local inst="$1/cache/python/v-3.12.0/python-3.12.0"
    mkdir -p "$inst/bin"
    printf '#!/bin/sh\necho "Python 3.12.0"\n' > "$inst/bin/python"
    printf '#!%s/.version-fox/temp/1734000000/python-3.12.0/bin/python\nprint("pip")\n' "$HOME" > "$inst/bin/pip"
    cp "$inst/bin/pip" "$inst/bin/pip3"
    chmod +x "$inst/bin/"*
    ln -s python "$inst/bin/python3"
}

use_it() {
    local inst="$HOME/.vfox/cache/python/v-3.12.0/python-3.12.0"
    echo "[$1]"
    ( eval "$(vfox activate bash)"; vfox use -g python@3.12.0 2>&1 ) | tr -d '\r' | grep -E 'Fixing|Shebang|Checked|Warning|Fixed|ready|healthy|issues|critical|manual|Now using|rror|problematic|not executable|Attempting' | cut -c1-200
    printf 'first line of bin/pip: '; head -1 "$inst/bin/pip" | sed "s#$HOME#~#"
}

echo; echo "##### 4. issue 74 part A on macOS: vfox use -g on a tree an old vfox left (shebang into .version-fox/temp), plugin of main against plugin of head"
for who in base pr; do
    echo; echo "--- plugin of $who"
    export HOME="$work/A-$who"; mkdir -p "$HOME"
    vfox add --source "$work/$who.zip" python 2>&1 | tail -1
    old_install "$HOME/.vfox"
    use_it "$who"
done

echo; echo "##### 5. a real install on macOS (uv-build 3.15.3): what the end of the install prints"
for who in base pr; do
    echo; echo "--- plugin of $who"
    export HOME="$work/B-$who"; mkdir -p "$HOME"
    vfox add --source "$work/$who.zip" python 2>&1 | tail -1
    vfox install -y python@3.15.3 2>&1 | tr -d '\r' | grep -E 'hebang|Checked|Warning|success|rror|uv-build' | cut -c1-200
    bin="$HOME/.vfox/cache/python/v-3.15.3/python-3.15.3/bin"
    printf 'bin holds %s regular files, %s with the owner execute bit\n' "$(find "$bin" -type f | wc -l | tr -d ' ')" "$(find "$bin" -type f -perm -100 | wc -l | tr -d ' ')"
done

echo; echo "##### 6. no execute bits, and a failing find (PATH has a find that exits 2), on macOS"
for who in base pr; do
    echo; echo "=== plugin of $who"
    export HOME="$work/C1-$who"; mkdir -p "$HOME" "$work/fakebin"
    printf '#!/bin/sh\necho "find: simulated failure" >&2\nexit 2\n' > "$work/fakebin/find"; chmod +x "$work/fakebin/find"
    vfox add --source "$work/$who.zip" python 2>&1 | tail -1
    old_install "$HOME/.vfox"
    PATH="$work/fakebin:$PATH" use_it "find exits 2"
    export HOME="$work/C2-$who"; mkdir -p "$HOME"
    vfox add --source "$work/$who.zip" python 2>&1 | tail -1
    old_install "$HOME/.vfox"
    chmod a-x "$HOME/.vfox/cache/python/v-3.12.0/python-3.12.0/bin/pip" "$HOME/.vfox/cache/python/v-3.12.0/python-3.12.0/bin/pip3" "$HOME/.vfox/cache/python/v-3.12.0/python-3.12.0/bin/python"
    use_it "no execute bits"
done
echo; echo "=== end of run.sh"
