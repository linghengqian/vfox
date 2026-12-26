#!/usr/bin/env bash
# go test of the release tool (as its README says: go test ./... -race), and a build, on each OS.
set -u
echo "runner: $VERIFY_OS"
cd "$VERIFY_REPOS/plugin-manifest-action"
git log -1 --format='tool HEAD %h %cI'
cat VERSION
go version
git --version
echo "=== go test ./..."
go test ./... 2>&1 | tail -60
echo "exit: ${PIPESTATUS[0]}"
echo "=== go test ./... -race"
go test ./... -race 2>&1 | tail -30
echo "exit: ${PIPESTATUS[0]}"
echo "=== go vet ./..."
go vet ./... 2>&1 | tail -20
echo "exit: ${PIPESTATUS[0]}"
