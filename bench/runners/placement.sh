#!/usr/bin/env bash
# Where did GitHub put each job? Reads the cloud and region from the head of every job log.
# Usage: placement.sh [number of recent runs]     updates results/runner_placement.csv (read-only API)
set -euo pipefail
here=$(cd "$(dirname "$0")" && pwd) out=$here/../results/runner_placement.csv
export REPO; REPO=$(git -C "$here" remote get-url origin | sed -E 's#.*github.com[:/]##; s#\.git$##')
[ -s "$out" ] || echo "job_id,run_id,label,created_at,started_at,job,cloud,region" >"$out"
place() { # place <job_id>,<run_id>,<label>,<created>,<started>,<name>
  head=$(gh api --allow-escape-sequences "repos/$REPO/actions/jobs/${1%%,*}/logs" 2>/dev/null | head -40 | sed -E 's/^[^Z]*Z //') || true
  region=$(sed -n 's/^\(Azure \)\{0,1\}Region: //p' <<<"$head" | head -1)
  [ -z "$region" ] || echo "$1,$(sed -n 's/^Cloud: //p' <<<"$head" | head -1),$region"
}
export -f place
gh run list -R "$REPO" --limit "${1:-40}" --json databaseId --jq '.[].databaseId' |
  xargs -P 10 -I{} gh api "repos/$REPO/actions/runs/{}/jobs?per_page=100" --jq '
    .jobs[] | select(.conclusion != "skipped" and .status == "completed" and .started_at != null)
    | [.id, .run_id, .labels[0], .created_at, .started_at, (.name | gsub("[,\"]"; ";"))] | map(tostring) | join(",")' |
  { grep -vFf <(cut -d, -f1 "$out" | tail -n +2 | sed 's/$/,/') || true; } |
  tr '\n' '\0' | xargs -0 -P 12 -I{} bash -c 'place "$1"' _ {} >>"$out"
wc -l <"$out"
