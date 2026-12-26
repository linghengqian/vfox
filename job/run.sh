# Runs the version list tool of vfox-clang as it is, then with a patch that adds every version prefix.dev lists.
set -u
cd "$RUNNER_TEMP"
mkdir -p crystal
curl -fsSL --retry 3 https://github.com/crystal-lang/crystal/releases/download/1.22.3/crystal-1.22.3-1-linux-x86_64-bundled.tar.gz | tar -xz -C crystal --strip-components=2
export PATH="$RUNNER_TEMP/crystal/bin:$PATH"
crystal --version | head -1
git -C "$VERIFY_REPOS/vfox-clang" log -1 --format='vfox-clang HEAD is %h %s' | cut -c1-90

mkdir -p orig/.github fixed/.github
cp "$VERIFY_REPOS/vfox-clang/.github/UpdateVersionList.cr" orig/.github/
cp "$VERIFY_REPOS/vfox-clang/.github/UpdateVersionList.cr" fixed/.github/
(cd fixed && patch -p1 < "$VERIFY_JOB/fix.patch")

echo "=== the published manifest (what users read)"
python3 - <<'PY'
import html, json, re, urllib.request
t = urllib.request.urlopen("https://github.com/version-fox/vfox-clang/releases/manifest", timeout=120).read().decode()
m = json.loads(html.unescape(re.search(r"<code>(.*?)</code>", t, re.S).group(1)))
json.dump(m, open("published.json", "w"))
print("conda-forge:", len(m["conda-forge"]), "versions, newest:", m["conda-forge"][:4])
PY

echo "=== the tool as it is in the repository"
crystal build --no-debug orig/.github/UpdateVersionList.cr -o tool_orig 2>&1 | tail -5
./tool_orig -o manifest_orig.md; echo "exit status: $?"
if [ -s manifest_orig.md ]; then echo "manifest_orig.md written ($(wc -l < manifest_orig.md) lines)"; else echo "no manifest written: the tool reports the published manifest as up to date"; fi

echo "=== the tool with the patch"
crystal build --no-debug fixed/.github/UpdateVersionList.cr -o tool_fixed 2>&1 | tail -5
./tool_fixed -o manifest_fixed.md; echo "exit status: $?"
python3 - <<'PY'
import json
new = json.loads(open("manifest_fixed.md").read().strip().strip("`").strip())
old = json.load(open("published.json"))
for key in new:
    added = [v for v in new[key] if v not in old.get(key, [])]
    removed = [v for v in old.get(key, []) if v not in new[key]]
    print("%-14s published %3d  patched %3d  added %-3d removed %d" % (key, len(old.get(key, [])), len(new[key]), len(added), len(removed)))
print("added to conda-forge:", [v for v in new["conda-forge"] if v not in old["conda-forge"]])
print("newest 14 patched:", new["conda-forge"][:14])
print("win-arm64 patched:", new["win-arm64"])
PY
