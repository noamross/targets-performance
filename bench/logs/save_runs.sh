#!/usr/bin/env bash
# Save the result lines of benchmark runs, because GitHub deletes logs after 90 days.
# Usage: save_runs.sh <run_id>...     writes bench/logs/raw/<run_id>.txt; collect.R reads them
#        save_runs.sh -r <run_id>...  runs of bench-runners-*.yml and bench-stores.yml: writes
#                                     bench/logs/raw/runners/; bench/runners/probe_results.R reads them
# REPO: the repository of the runs, if it is not that of the origin remote.
# First line: run id, commit, start time. Then TIME (job, result, start, end), STEP (job, step, start, end)
# and result lines.
set -euo pipefail
here=$(cd "$(dirname "$0")" && pwd) out=$here/raw
if [ "$1" = -r ]; then
  shift && out=$out/runners
  export LINES='^([A-Z][A-Z_]*\||Cloud: |(Azure )?Region: )'
fi
repo=${REPO:-$(git -C "$here" remote get-url origin | sed -E 's#.*github.com[:/]##; s#\.git$##')}
mkdir -p "$out"
save() {
  [ "$(gh api "repos/$repo/actions/runs/$1" --jq .status)" = completed ] || { echo "$1 is still running" >&2; return 1; }
  gh api "repos/$repo/actions/runs/$1" --jq '"RUN|\(.id)|\(.head_sha[0:7])|\(.created_at)|\(.conclusion)"' >"$out/$1.tmp"
  gh api --paginate "repos/$repo/actions/runs/$1/jobs?per_page=100" --jq '
    .jobs[] | select(.conclusion != "skipped" and .status == "completed")
    | "TIME|\(.name)|\(.conclusion)|\(.started_at)|\(.completed_at)"' >>"$out/$1.tmp"
  gh api --paginate "repos/$repo/actions/runs/$1/jobs?per_page=100" --jq '
    .jobs[] | select(.conclusion != "skipped" and .status == "completed") | .name as $job
    | .steps[] | select(.name | test("Initialize containers|actions/cache|Pull image|Install and smoke"))
    | "STEP|\($job)|\(.name)|\(.started_at)|\(.completed_at)"' >>"$out/$1.tmp"
  "$here/ci_rows.sh" "$1" >>"$out/$1.tmp"
  mv "$out/$1.tmp" "$out/$1.txt"
  echo "$1: $(wc -l <"$out/$1.txt") lines"
}
jobs=() failed=0
for id in "$@"; do save "$id" & jobs+=($!); done
for job in "${jobs[@]}"; do wait "$job" || failed=1; done
exit $failed
