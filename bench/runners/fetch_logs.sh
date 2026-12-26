#!/usr/bin/env bash
# Download the job logs of workflow runs, one file per job (<job id>-<name>.log), without time stamps.
# Usage: fetch_logs.sh <folder> <run_id>...
set -euo pipefail
out=$1 && shift
repo=$(git -C "$(dirname "$0")" remote get-url origin | sed -E 's#.*github.com[:/]##; s#\.git$##')
for run in "$@"; do
  mkdir -p "$out/$run"
  gh api "repos/$repo/actions/runs/$run/jobs?per_page=100" --paginate \
    --jq '.jobs[] | select(.conclusion != "skipped") | [.id, .name] | @tsv' |
    {
      while IFS=$'\t' read -r id name; do
        gh api --allow-escape-sequences "repos/$repo/actions/jobs/$id/logs" 2>/dev/null |
          LC_ALL=C sed -E 's/^[^Z]*Z //' >"$out/$run/$id-$(tr -cs 'A-Za-z0-9.\n' - <<<"$name").log" &
      done
      wait
    } &
done
wait
