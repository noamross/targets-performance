#!/usr/bin/env bash
# Print the ROW and RESULT lines of a benchmark run.
# Usage: bench/ci_rows.sh <run_id>     (repo from the origin remote)
set -euo pipefail
repo=$(git -C "$(dirname "$0")" remote get-url origin | sed -E 's#.*github.com[:/]##; s#\.git$##')
gh api --paginate "repos/$repo/actions/runs/$1/jobs?per_page=100" \
  --jq '.jobs[] | select(.conclusion != "skipped" and .status == "completed") | [.id, .name] | @tsv' |
  while IFS=$'\t' read -r id name; do
    gh api --allow-escape-sequences "repos/$repo/actions/jobs/$id/logs" |
      LC_ALL=C sed -E 's/^[^Z]*Z //' | LC_ALL=C grep -E '^((ROW|WEBR|LOADER|SIZE|DEV|JOB),|(RESULT|FACT|CAP|WF|ENV|PRE|PULL|EDGE|SRC)\|)|T[0-9:]+$' |
      LC_ALL=C grep -v 'echo ' | sed "s#^#$name :: #" || true # a job may print none of these
  done
