#!/usr/bin/env bash
# Start pipeline runs one after another, each when at most ROOM jobs of the repository are active,
# so that other work keeps its share of the 20 jobs that the account may run at once.
# Usage: run_series.sh <file> with one run per line: the -f options of gh workflow run
# Prints the run id of each. Only starts workflows of this repository.
set -euo pipefail
repo=$(git -C "$(dirname "$0")" remote get-url origin | sed -E 's#.*github.com[:/]##; s#\.git$##')
branch=$(git -C "$(dirname "$0")" branch --show-current)
active() {
  for status in in_progress queued; do
    gh api "repos/$repo/actions/runs?status=$status&per_page=30" --jq '.workflow_runs[].id'
  done | sort -u | while read -r run; do
    gh api "repos/$repo/actions/runs/$run/jobs?per_page=100" --jq '[.jobs[] | select(.status != "completed")] | length'
  done | awk '{n += $1} END {print n + 0}'
}
while read -r -u 9 line; do
  [ -n "$line" ] || continue
  until [ "$(active)" -le "${ROOM:-6}" ]; do sleep 10; done
  eval "gh workflow run bench-runners-pipeline.yml -R '$repo' --ref '$branch' $line" | grep -oE '[0-9]+$' | tr '\n' ' '
  echo "$(date -u +%T) $line"
  sleep 20 # until the new run and its workers show up as active
done 9<"$1"
