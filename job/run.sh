JOB=$VERIFY_JOB
export JOB VERIFY_JOB VERIFY_REPOS VERIFY_BIN VERIFY_OUT RUNNER_TEMP VERIFY_OS
# every scenario script of the review, one after the other, each as it stands in the review folder
for s in $(ls "$JOB"/s*.sh | sort -V); do
  echo; echo "################ $(basename "$s")"
  bash "$s" 2>&1 | cut -c1-300
  echo "[exit ${PIPESTATUS[0]}]"
done
