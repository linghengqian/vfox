#!/usr/bin/env bash
# Needs: Linux or macOS, vfox 1.1.1 on PATH, git, and network (GitHub and conda-forge). The plain install at the end downloads clang.
export HOME="$(mktemp -d)"; cd "$HOME" || exit 1
unset VFOX_HOME; for v in $(compgen -e | grep '^__VFOX'); do unset "$v"; done
git clone --quiet https://github.com/version-fox/vfox-clang.git
git -C vfox-clang archive --format=zip -o "$HOME/p.zip" HEAD
vfox --version
git -C vfox-clang log -1 --format='vfox-clang %h'
vfox add --source "$HOME/p.zip" clang >/dev/null
clean() { tr '\r' '\n' | sed $'s/\x1b\\[[0-9;]*m//g' | grep -vE '%|^[[:space:]]*$'; }
echo "== install as mycopy"
vfox install --yes clang@18.1.8 --as mycopy 2>&1 | clean
echo "exit status: ${PIPESTATUS[0]}"
echo "== plain install"
vfox install --yes clang@18.1.8 2>&1 | clean
vfox exec clang@18.1.8 -- clang --version
