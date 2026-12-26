#!/usr/bin/env bash
# How many runners does the sbatch stand-in ask for? Uses fake workers and a fake `gh`; needs jq
# and procps. Run in a container from the repository root:
#   docker run --rm -v "$PWD:/repo:ro" gha-parallel-test bash /repo/gha-parallel/tests/test_sbatch_count.sh
set -euo pipefail
bin=$(mktemp -d) && export PATH="$bin:$PATH" WORKER_LOGS=$bin/logs
printf '#!/usr/bin/env bash\nsleep 30\n' >"$bin/fake-worker"
printf '#!/usr/bin/env bash\ncat >/dev/null\n' >"$bin/gh"
chmod +x "$bin"/*
export LOCAL_WORKERS=4 PROCESSES=4 MAX_RUNNERS=3 ADDRESS=a RUNNER_LABEL=x WORKER_WORKFLOW=w.yml
export GITHUB_RUN_ID=1 GITHUB_REPOSITORY=a/b GITHUB_REF_NAME=c
failed=0
ask() { # ask <workers> <expected end of the log line>
  got=$(printf '#!/bin/sh\n#SBATCH --array=1-%s\nfake-worker\n' "$1" | /repo/gha-parallel/experiments/sbatch | cut -d'|' -f3-)
  [ "$got" = "asked $1|$2" ] && echo "ok: $got" || { echo "FAIL: $got, expected $2"; failed=1; }
}
ask 1 "here 1|runners 0"
ask 5 "here 3|runners 1"  # two workers too many for one local machine: one runner, two spare
ask 10 "here 0|runners 2" # the two spare ones count
ask 3 "here 0|runners 1"  # nothing is left over
ask 1 "here 0|runners 0"  # one spare again

# crew can send several requests in the same moment: still 4 workers here and 3 runners for 16.
for round in 1 2 3; do
  pkill -f -- '--args local-worker$' || true
  export WORKER_LOGS=$bin/logs-$round
  pids=()
  for workers in 1 1 1 11 2; do
    printf '#!/bin/sh\n#SBATCH --array=1-%s\nfake-worker\n' "$workers" | /repo/gha-parallel/experiments/sbatch >/dev/null &
    pids+=($!)
  done
  wait "${pids[@]}"
  got=$(awk -F'|' '{sub("here ", "", $4); sub("runners ", "", $5); h += $4; r += $5} END {print "here " h ", runners " r}' "$WORKER_LOGS/sbatch.txt")
  [ "$got" = "here 4, runners 3" ] && echo "ok: at once, $got" || { echo "FAIL: at once, $got"; failed=1; }
done
exit $failed
