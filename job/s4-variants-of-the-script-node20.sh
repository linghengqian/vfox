# scenario: quoted glob, a directory, no argument and a small runner script, on Node 20.18
# cut from ci-v1/run.sh (line ranges 1-47, 69-71, 91-123); the job ran the whole file on ubuntu-latest and windows-latest
# version-vault pull request 61: pnpm test on main and on the pull request, as the CI job runs it (Node 20.18 from .node-version,
# pnpm 10.33.2 from packageManager), on Linux and Windows, then the alternatives and a new test file added later.
set -u
export LC_ALL=C.UTF-8
case "$VERIFY_OS" in
  windows*) WIN=1; T=$(cygpath -u "$RUNNER_TEMP"); REPOS=$(cygpath -u "$VERIFY_REPOS"); NODEOS=win-x64 ;;
  *) WIN=0; T=$RUNNER_TEMP; REPOS=$VERIFY_REPOS; NODEOS=linux-x64 ;;
esac
PY=$(command -v python3 || command -v python || true)
[ -n "$PY" ] || { echo "no python"; exit 2; }
BASEPATH=$PATH
native() { if [ "$WIN" = 1 ]; then cygpath -m "$1"; else printf '%s' "$1"; fi; }
plain() { sed 's/\x1b\[[0-9;?]*[A-Za-z]//g' | tr -d '\r'; }
section() { echo; echo "######## $*"; }
echo "=== runner $VERIFY_OS"
echo "node that the runner has by default: $(node -v 2>&1 | head -1) ($(command -v node))"

fetch_node() { # VERSION-PREFIX DEST-DIR: the newest release of that line; prints the directory of node
  local ver f
  ver=$("$PY" -I -c 'import json,sys,urllib.request; d=json.load(urllib.request.urlopen("https://nodejs.org/dist/index.json")); print(next(x["version"] for x in d if x["version"].startswith(sys.argv[1])))' "$1")
  if [ "$WIN" = 1 ]; then f=node-$ver-$NODEOS.zip; else f=node-$ver-$NODEOS.tar.xz; fi
  curl -fsSL --retry 3 -o "$T/$f" "https://nodejs.org/dist/$ver/$f" || return 1
  mkdir -p "$2"
  if [ "$WIN" = 1 ]; then "$PY" -I -c 'import sys,zipfile; zipfile.ZipFile(sys.argv[1]).extractall(sys.argv[2])' "$(native "$T/$f")" "$(native "$2")"; else tar -xJf "$T/$f" -C "$2"; fi
  if [ "$WIN" = 1 ]; then printf '%s' "$2/node-$ver-$NODEOS"; else printf '%s' "$2/node-$ver-$NODEOS/bin"; fi
}
N20=$(fetch_node v20.18. "$T/n20"); N22=$(fetch_node v22. "$T/n22")
echo "node 20 line: $N20"; echo "node 22 line: $N22"
PNPMG="$T/pnpmg"; mkdir -p "$PNPMG"
use_node() { export PATH="$1:$PNPMG:$PNPMG/bin:$BASEPATH"; }
use_node "$N20"
echo "node $(node -v), npm $(npm -v)"
npm install -g pnpm@10.33.2 --prefix "$(native "$PNPMG")" --no-fund --no-audit 2>&1 | tail -2
echo "pnpm $(pnpm -v)"

REPO="$REPOS/version-vault"
git -C "$REPO" fetch -q origin pull/61/head && git -C "$REPO" branch -f pr FETCH_HEAD
git -C "$REPO" log -1 --format='main: %h %s' HEAD | cut -c1-100
git -C "$REPO" log -1 --format='pr:   %h %s' pr | cut -c1-100
for n in main pr; do
  rm -rf "$T/vv-$n"; mkdir -p "$T/vv-$n"
  git -C "$REPO" archive "$([ $n = main ] && echo HEAD || echo pr)" | tar -x -C "$T/vv-$n"
done
echo "files that differ between the trees:"; (cd "$T" && diff -rq vv-main vv-pr | sed 's#^#  #')
echo "scripts.test of main: $(cd "$T/vv-main" && "$PY" -I -c 'import json; print(json.load(open("package.json"))["scripts"]["test"])')"
echo "scripts.test of the pr:  $(cd "$T/vv-pr" && "$PY" -I -c 'import json; print(json.load(open("package.json"))["scripts"]["test"])')"

for n in main pr; do
  (cd "$T/vv-$n" && echo "--- $n: pnpm install --frozen-lockfile" && pnpm install --frozen-lockfile 2>&1 | plain | tail -4 | cut -c1-160)
done
section "4. variants of the script on node 20.18 (the pr tree; each prints what happened)"
variant() { # NAME SCRIPT [NODE-DIR]
  ( cd "$T/vv-pr" && cp package.json package.json.keep
    "$PY" -I - "$2" <<'PYEOF'
import json, sys
d = json.load(open("package.json"))
d["scripts"]["test"] = sys.argv[1]
json.dump(d, open("package.json", "w"), indent=2)
PYEOF
    use_node "${3:-$N20}"
    echo "--- $1: node $(node -v): $2"
    out=$(timeout 300 pnpm test 2>&1 < /dev/null); rc=$?
    echo "$out" | plain | tail -8 | cut -c1-200
    echo "[exit $rc] summary: $(echo "$out" | plain | grep -E '^(# |ℹ )?(tests|pass|fail) ' | tr '\n' ' ')"
    cp package.json.keep package.json )
}
variant "quoted glob, node 20.18" 'tsx --test "tests/*.test.ts"'
variant "directory, node 20.18" 'tsx --test tests/'
variant "no argument, node 20.18" 'tsx --test'
mkdir -p "$T/vv-pr/scripts"
cat > "$T/vv-pr/scripts/run-tests.mjs" <<'JS'
import { readdirSync } from "node:fs";
import { spawnSync } from "node:child_process";

const files = readdirSync("tests")
  .filter((name) => name.endsWith(".test.ts"))
  .sort()
  .map((name) => `tests/${name}`);
const result = spawnSync(process.execPath, ["--import", "tsx", "--test", ...files], { stdio: "inherit" });
process.exit(result.status ?? 1);
JS
variant "small runner script, node 20.18" 'node scripts/run-tests.mjs'

section "done"
