# scenario: a passing and a failing test file added to tests/, main's script, the pull request's script and the quoted glob, Node 20.18 and 22
# cut from ci-v2/run.sh (line ranges 1-76, 77-93); the job ran the whole file on ubuntu-latest and windows-latest
# version-vault pull request 61, second job: what each form of the test script does with a test file that is added later (passing and failing),
# mutants of the script of the pull request, with Node 20.18 as .node-version asks and with Node 22.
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

fetch_node() { # VERSION-PREFIX DEST-DIR: the newest release of that line; prints the directory that holds node
  local ver f
  ver=$("$PY" -I -c 'import json,sys,urllib.request; d=json.load(urllib.request.urlopen("https://nodejs.org/dist/index.json")); print(next(x["version"] for x in d if x["version"].startswith(sys.argv[1])))' "$1")
  if [ "$WIN" = 1 ]; then f=node-$ver-$NODEOS.zip; else f=node-$ver-$NODEOS.tar.xz; fi
  curl -fsSL --retry 3 -o "$T/$f" "https://nodejs.org/dist/$ver/$f" || return 1
  mkdir -p "$2"
  if [ "$WIN" = 1 ]; then "$PY" -I -c 'import sys,zipfile; zipfile.ZipFile(sys.argv[1]).extractall(sys.argv[2])' "$(native "$T/$f")" "$(native "$2")"; else tar -xJf "$T/$f" -C "$2"; fi
  if [ "$WIN" = 1 ]; then printf '%s' "$2/node-$ver-$NODEOS"; else printf '%s' "$2/node-$ver-$NODEOS/bin"; fi
}
N20=$(fetch_node v20.18. "$T/n20"); N22=$(fetch_node v22. "$T/n22")
PNPMG="$T/pnpmg"; mkdir -p "$PNPMG"
use_node() { export PATH="$1:$PNPMG:$PNPMG/bin:$BASEPATH"; }
use_node "$N20"
echo "node $(node -v) (20 line), $(PATH="$N22:$BASEPATH" node -v) (22 line)"
npm install -g pnpm@10.33.2 --prefix "$(native "$PNPMG")" --no-fund --no-audit 2>&1 | tail -1
echo "pnpm $(pnpm -v)"

REPO="$REPOS/version-vault"
git -C "$REPO" fetch -q origin pull/61/head && git -C "$REPO" branch -f pr FETCH_HEAD
git -C "$REPO" log -1 --format='main: %h %s' HEAD | cut -c1-100
git -C "$REPO" log -1 --format='pr:   %h %s' pr | cut -c1-100
for n in main pr; do
  rm -rf "$T/vv-$n"; mkdir -p "$T/vv-$n"
  git -C "$REPO" archive "$([ $n = main ] && echo HEAD || echo pr)" | tar -x -C "$T/vv-$n"
  (cd "$T/vv-$n" && pnpm install --frozen-lockfile > /dev/null 2>&1; echo "$n: install exit $?")
done
SCRIPT_MAIN=$(cd "$T/vv-main" && "$PY" -I -c 'import json; print(json.load(open("package.json"))["scripts"]["test"])')
SCRIPT_PR=$(cd "$T/vv-pr" && "$PY" -I -c 'import json; print(json.load(open("package.json"))["scripts"]["test"])')
echo "scripts.test of main: $SCRIPT_MAIN"
echo "scripts.test of the pr: $SCRIPT_PR"

# t TREE LABEL NODEDIR SCRIPT: sets scripts.test of the tree, runs pnpm test, prints exit status, counts and which added tests ran
t() {
  ( cd "$T/vv-$1" && cp package.json package.json.keep
    "$PY" -I - "$4" <<'PYEOF'
import json, sys
d = json.load(open("package.json"))
d["scripts"]["test"] = sys.argv[1]
json.dump(d, open("package.json", "w"), indent=2)
PYEOF
    use_node "$3"
    out=$(timeout 300 pnpm test 2>&1 < /dev/null); rc=$?
    ran=""; echo "$out" | grep -q "zz-added ran" && ran="$ran added-passing-file-ran"; echo "$out" | grep -q "zz-failing ran" && ran="$ran added-failing-file-ran"
    echo "--- $2 | node $(node -v) | $4"
    echo "    exit $rc | $(echo "$out" | plain | grep -E '^# (tests|pass|fail) ' | tr '\n' ' ')|${ran:- no added file ran}"
    echo "$out" | plain | grep -E "Could not find|ERR_|Error:" | head -2 | cut -c1-160 | sed 's/^/    /'
    cp package.json.keep package.json )
}
addfile() { # NAME TESTNAME BODY
  cat > "$T/vv-$1/tests/$2.test.ts" <<TS
import assert from "node:assert/strict";
import test from "node:test";

test("$2 ran", () => {
  $3
});
TS
}
clean() { rm -f "$T/vv-main/tests/zz-"*.test.ts "$T/vv-pr/tests/zz-"*.test.ts; }

section "1. a passing test file is added to tests/ (tests/zz-added.test.ts): which scripts run it"
clean; addfile main zz-added "assert.equal(1 + 1, 2);"; addfile pr zz-added "assert.equal(1 + 1, 2);"
t main "main's script" "$N20" "$SCRIPT_MAIN"
t main "main's script" "$N22" "$SCRIPT_MAIN"
t pr "the pull request's script" "$N20" "$SCRIPT_PR"
t pr "the pull request's script" "$N22" "$SCRIPT_PR"
t pr "quoted glob (the other option in the pull request text)" "$N22" 'tsx --test "tests/*.test.ts"'

section "2. a failing test file is added (tests/zz-failing.test.ts): does pnpm test notice"
clean; addfile main zz-failing "assert.equal(1, 2);"; addfile pr zz-failing "assert.equal(1, 2);"
t main "main's script" "$N20" "$SCRIPT_MAIN"
t main "main's script" "$N22" "$SCRIPT_MAIN"
t pr "the pull request's script" "$N20" "$SCRIPT_PR"
t pr "the pull request's script" "$N22" "$SCRIPT_PR"
t pr "quoted glob (the other option in the pull request text)" "$N22" 'tsx --test "tests/*.test.ts"'
clean

section "done"
