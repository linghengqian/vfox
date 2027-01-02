cp "$VERIFY_JOB/zz_probe_test.go" internal/shared/util/
go test -count=1 ./internal/shared/util -run '^TestZZProbe$' -v 2>&1 | grep -E 'PROBE|^ok|FAIL|panic' | sed 's/.\{200,\}/&\n/' | cut -c1-200
rm internal/shared/util/zz_probe_test.go
