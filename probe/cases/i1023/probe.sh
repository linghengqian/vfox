#!/usr/bin/env bash
# probe for version-fox/vfox#1023: Lua fs.move fails with "invalid cross-device link" across file systems
# platforms: linux
# The second file system is /dev/shm (tmpfs), as in the issue; macOS has no /dev/shm and a Windows runner
# needs a second drive letter, so this probe only runs on Linux.
. "${PROBE_LIB:?run this through probe/run-probes.sh}"
newcase fsmove

# plain: drop ANSI colour sequences from vfox's output (a literal ESC works in GNU and BSD sed).
esc=$(printf '\033')
plain() { sed "s/${esc}\[[0-9;]*m//g"; }

section "premise: /dev/shm and HOME are different mounts (rename cannot cross them)"
df -P /dev/shm | awk 'NR > 1 { print "/dev/shm is on the mount " $NF }'
df -P "$HOME" | awk 'NR > 1 { print "HOME is on the mount     " $NF }'

cat >fsmove.lua <<'LUA'
PLUGIN = {name = "fsmove", version = "0.0.1", description = "x", author = "x", minRuntimeVersion = "0.0.0"}
function PLUGIN:Available(ctx) return {{version = "1.0.0"}} end
function PLUGIN:PreInstall(ctx) return {version = ctx.version} end
function PLUGIN:EnvKeys(ctx) return {} end
function PLUGIN:PostInstall(ctx)
  local fs = require("fs")
  os.execute("mkdir -p /dev/shm/stage/dir && echo hello > /dev/shm/stage/file.txt && echo nested > /dev/shm/stage/dir/n.txt")
  print("fs.move file:", pcall(fs.move, "/dev/shm/stage/file.txt", ctx.rootPath .. "/file.txt"))
  print("fs.move dir: ", pcall(fs.move, "/dev/shm/stage/dir", ctx.rootPath .. "/dir"))
  print("fs.copy file:", pcall(fs.copy, "/dev/shm/stage/file.txt", ctx.rootPath .. "/copy.txt"))
end
LUA
rm -rf /dev/shm/stage

section "the issue's plugin, fsmove.lua"
show cat fsmove.lua

section "vfox add --source ./fsmove.lua"
show vfox add --source ./fsmove.lua 2>&1 | plain

section "vfox install -y fsmove@1.0.0"
show vfox install -y fsmove@1.0.0 2>&1 | plain

section "what ended up in the version directory"
show env LC_ALL=C ls -A "$HOME/.vfox/cache/fsmove/v-1.0.0"

section "what is still in the source directory"
show env LC_ALL=C ls -A /dev/shm/stage /dev/shm/stage/dir

section "control: mv moves the same file and directory between the same two mounts"
show mv /dev/shm/stage/file.txt "$CASE/moved-by-mv.txt"
show mv /dev/shm/stage/dir "$CASE/moved-by-mv-dir"
show env LC_ALL=C ls -A /dev/shm/stage "$CASE/moved-by-mv-dir"
rm -rf /dev/shm/stage
