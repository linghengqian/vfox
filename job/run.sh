# Template: the tests of one pull request on a runner (copy this folder, see README.md in it).
# Job folder: setup.env (BUILD_MAIN=1, MAIN_REF=refs/pull/N/merge), matrix.json, tests.txt, mut-*.patch (optional), extra.sh (optional).
set -u
cd "$VERIFY_SRC"
export CI=true GITHUB_ACTIONS=true LC_ALL=C.UTF-8
# The runner is thrown away, so let the CLI tests write the Windows registry; without this they are skipped there.
export VFOX_TEST_WINDOWS_REGISTRY=1
git config user.email ci-verify@users.noreply.github.com; git config user.name ci-verify
MERGE=$(git rev-parse HEAD)
git fetch -q --deepen=1 origin 2>&1 | tail -1
git rev-parse -q --verify HEAD^1 >/dev/null || { echo 'checkout too shallow'; exit 2; }
BASE=$(git rev-parse HEAD^1)
echo "== merge ${MERGE:0:8} (PR merged into main ${BASE:0:8}) on $VERIFY_OS"
go version
TESTFILES=$(git diff --name-only "$BASE" "$MERGE" -- '*_test.go')
GOFILES=$(git diff --name-only --diff-filter=AM "$BASE" "$MERGE" -- '*.go')
echo "== gofmt -l (changed files)"; [ -n "$GOFILES" ] && gofmt -l $GOFILES
echo "== go build, go vet"; go build ./... 2>&1 | tail -5; go vet ./... 2>&1 | tail -10
run_tests() {
  [ -f "$VERIFY_JOB/tests.txt" ] || { echo "(no tests.txt)"; return; }
  while read -r pkg re; do
    [ -z "$pkg" ] && continue
    if [ -z "$re" ] || [ "$re" = "-" ]; then
      go test -count=1 "$pkg" 2>&1 | tail -${TAIL:-25}
    else
      go test -count=1 "$pkg" -run "$re" -v 2>&1 | grep -E '^( *--- (PASS|FAIL|SKIP)|PASS|FAIL|ok|panic|.*\[build failed\]|#|[a-z./_]+\.go:[0-9]+)' | tail -${TAIL:-60}
    fi
  done < "$VERIFY_JOB/tests.txt"
}
echo; echo "== 1. the tests on the merge tree (PR + main)"; run_tests
echo; echo "== 2. the PR's test files on the production code of main (they must fail there)"
git checkout -q -f "$BASE"; [ -n "$TESTFILES" ] && git checkout -q "$MERGE" -- $TESTFILES; run_tests
git checkout -q -f "$MERGE"; git clean -fdq
n=3
for p in "$VERIFY_JOB"/mut-*.patch; do
  [ -f "$p" ] || continue
  echo; echo "== $n. mutant $(basename "$p" .patch)"; n=$((n+1))
  git checkout -q -f "$MERGE"; git clean -fdq
  if git apply "$p"; then go build ./... 2>&1 | tail -3; run_tests; else echo "patch does not apply"; fi
done
git checkout -q -f "$MERGE"; git clean -fdq
if [ -f "$VERIFY_JOB/extra.sh" ]; then echo; echo "== extra.sh (merge tree is checked out, PR binary: vfox-main in $VERIFY_BIN)"; bash "$VERIFY_JOB/extra.sh"; echo "[extra] exit $?"; fi
