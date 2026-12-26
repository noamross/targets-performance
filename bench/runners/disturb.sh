#!/usr/bin/env bash
# Break a pipeline run on purpose. Usage: disturb.sh worker|crash
#   worker  cancel the first worker run 25 seconds after it has begun to work
#   crash   cancel this run, the main one, 75 seconds after its pipeline has started
set -uo pipefail
if [ "$1" = crash ]; then
  sleep 75
  run=$GITHUB_RUN_ID
else
  until run=$(gh run list -R "$GITHUB_REPOSITORY" --workflow "$WORKER_WORKFLOW" --limit 20 --json databaseId,displayTitle,status \
    --jq "[.[] | select(.status == \"in_progress\" and (.displayTitle | endswith(\"$GITHUB_RUN_ID\")))][0].databaseId // empty") &&
    [ -n "$run" ]; do sleep 4; done
  sleep 25
fi
echo "DISTURB|$(date +%s)|cancelled run $run"
gh run cancel "$run" -R "$GITHUB_REPOSITORY"
