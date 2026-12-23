#!/usr/bin/env bash
# probe for version-fox/vfox#1112: `vfox upgrade` of the released 1.1.0 build of this platform, against the real
# github.com. Linux and Windows also run the 32-bit x86 build ("i386"), which asks for a name no release has.
# needs: curl
. "${PROBE_LIB:?run this through probe/run-probes.sh}"
newcase hw4
ver=1.1.0
case "$PROBE_OS" in
  linux) os=linux ext=tar.gz ;;
  macos) os=macos ext=tar.gz ;;
  windows) os=windows ext=zip ;;
  *) echo "unknown OS"; exit 0 ;;
esac
case "$(uname -m)" in
  x86_64 | amd64) arch=x86_64 ;;
  arm64 | aarch64) arch=aarch64 ;;
  *) arch=$(uname -m) ;;
esac
archs=$arch
if [ "$PROBE_OS" = linux ] || [ "$PROBE_OS" = windows ]; then archs="$arch i386"; fi
for a in $archs; do
  section "released $ver build: ${os}_$a"
  name=vfox_${ver}_${os}_$a.$ext
  mkdir -p "$CASE/dl-$a"
  http=$(curl -sSL -o "$CASE/dl-$a/$name" -w '%{http_code}' "https://github.com/version-fox/vfox/releases/download/v$ver/$name")
  echo "download $name: HTTP $http"
  if [ "$ext" = zip ]; then
    powershell -NoProfile -Command "Expand-Archive -LiteralPath '$(cygpath -w "$CASE/dl-$a/$name")' -DestinationPath '$(cygpath -w "$CASE/dl-$a/x")'" >/dev/null 2>&1
  else
    mkdir -p "$CASE/dl-$a/x"
    tar -xzf "$CASE/dl-$a/$name" -C "$CASE/dl-$a/x" 2>&1
  fi
  exe=$(find "$CASE/dl-$a/x" -type f \( -name vfox -o -name vfox.exe \) | head -1)
  if [ -z "$exe" ]; then echo "no vfox executable in the archive"; continue; fi
  chmod +x "$exe" 2>/dev/null
  show "$exe" --version
  show "$exe" upgrade
  show "$exe" --version
done
