#!/usr/bin/env bash
# Cost and speed of pipeline runs, with the worker runs that each one started.
# Usage: summarise_run.sh <run_id>...
# Adds to results/pipeline_runs.csv, pipeline_jobs.csv and pipeline_tasks.csv
set -euo pipefail
here=$(cd "$(dirname "$0")" && pwd) results=$here/../results
repo=$(git -C "$here" remote get-url origin | sed -E 's#.*github.com[:/]##; s#\.git$##')
jobs=$results/pipeline_jobs.csv tasks=$results/pipeline_tasks.csv runs=$results/pipeline_runs.csv
[ -s "$runs" ] || echo "pipeline,label,mode,with,store,tunnel,seconds_idle,runner,worker_runner,machines,processes,local_workers,work,history,disturb,commit,started_at,start,end" >"$runs"
[ -s "$jobs" ] || echo "pipeline,title,run_id,job_id,job,runner_label,runner,created_at,started_at,completed_at,conclusion,cloud,region,cpu" >"$jobs"
[ -s "$tasks" ] || echo "pipeline,kind,name,runner,pid,start,end" >"$tasks"
logs=$(mktemp -d) && trap 'rm -rf "$logs"' EXIT
workers=$(gh run list -R "$repo" --workflow gha-parallel-worker.yml --limit 200 --json databaseId,displayTitle \
  --jq '.[] | "\(.databaseId) \(.displayTitle)"')
for run in "$@"; do
  if grep -q "^$run," "$jobs"; then echo "$run is there already"; continue; fi
  title=$(gh api "repos/$repo/actions/runs/$run" --jq .display_title)
  children=$(sed -n "s/^\([0-9]*\) .*for run $run\$/\1/p" <<<"$workers")
  if [ -n "$(for id in $run $children; do gh api "repos/$repo/actions/runs/$id" --jq .status; done | grep -v completed)" ]; then
    echo "$run is still running"; continue
  fi
  # shellcheck disable=SC2086
  "$here/fetch_logs.sh" "$logs" $run $children
  for id in $run $children; do
    gh api "repos/$repo/actions/runs/$id/jobs?per_page=100" --jq '
      .jobs[] | select(.conclusion != "skipped")
      | [.run_id, .id, .name, .labels[0], .runner_name, .created_at, .started_at, .completed_at, .conclusion] | @tsv' |
      while IFS=$'\t' read -r run_id job rest; do
        log=$(echo "$logs/$id/$job"-*.log)
        printf '%s,"%s",%s,%s,%s,%s,%s,"%s"\n' "$run" "$title" "$run_id" "$job" "$(tr '\t' , <<<"${rest//,/;}")" \
          "$(sed -n 's/^Cloud: //p' "$log" | head -1)" \
          "$(sed -nE 's/^(Azure )?Region: //p' "$log" | head -1)" "$(sed -n 's/^CPU|//p' "$log" | head -1)"
      done >>"$jobs"
  done
  read -r commit started < <(gh api "repos/$repo/actions/runs/$run" --jq '"\(.head_sha[:7]) \(.run_started_at)"')
  sed -n 's/^SETUP|//p' "$logs/$run"/*-main.log | jq -r --arg run "$run" --arg commit "$commit" --arg started "$started" \
    --arg times "$(sed -n 's/^PIPELINE|//p' "$logs/$run"/*-main.log)" '
    [$run, .label, .mode, .with, .store, .tunnel, .seconds_idle, .runner, .worker_runner, (.machines | fromjson | length),
     .processes, .local_workers, .work, .history, .disturb, $commit, $started] + ($times | split("|") + ["", ""])[:2] | @csv' >>"$runs"
  cat "$logs"/*/*.log | grep -hoE '^(TASK|SBATCH)\|.*' | sort -u |
    awk -F'|' -v p="$run" -v OFS=, '
      $1 == "TASK" {print p, "task", $2, $3, $4, $5, $6}
      $1 == "SBATCH" {print p, "launch", $3 " " $4 " " $5, "", "", $2, ""}' >>"$tasks"
  rm -rf "${logs:?}"/*
done
