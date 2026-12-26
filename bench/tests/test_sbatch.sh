#!/usr/bin/env bash
# Run the test pipeline with the sbatch stand-in and a fake `gh` that starts the "remote" workers
# on this machine. Run in a container from the repository root:
#   docker run --rm --platform linux/arm64 -v "$PWD:/repo:ro" ubuntu:24.04 bash /repo/gha-parallel/tests/test_sbatch.sh
set -euo pipefail
export DEBIAN_FRONTEND=noninteractive
{ apt-get update && apt-get install -y curl ca-certificates jq procps; } >/dev/null 2>&1
mkdir /work && cp -R /repo/gha-parallel /work/ && cd /work/gha-parallel
experiments/setup.sh . && export PATH="$PWD/.rvenv/bin:$PATH"

cat >/usr/local/bin/gh <<'GH'
#!/usr/bin/env bash
inputs=$(cat) && echo "$inputs" >>/tmp/gh.json
machines=$(jq -r '.machines | fromjson | length' <<<"$inputs")
for _ in $(seq $((machines * $(jq -r .processes <<<"$inputs")))); do
  RUNNER_NAME=remote nohup bash -c "$(jq -r .call <<<"$inputs")" >>/tmp/remote.log 2>&1 &
done
GH
chmod +x /usr/local/bin/gh

export SUBMIT=$PWD/experiments/sbatch CREW_WORKERS=6 LOCAL_WORKERS=2 PROCESSES=2 MAX_RUNNERS=2 SECONDS_IDLE=4
export RUNNER_LABEL=x WORKER_WORKFLOW=w.yml ADDRESS=none RUNNER_NAME=main
export GITHUB_RUN_ID=1 GITHUB_REPOSITORY=a/b GITHUB_REF_NAME=c WIDTH=16 UNITS=8 NARROW_UNITS=60
cd experiments/pipeline
Rscript -e 'targets::tar_make(reporter = "terse")' 2>&1 | tail -4
cat /tmp/workers/sbatch.txt
grep -h '^TASK' /tmp/workers/* /tmp/remote.log | cut -d'|' -f3 | sort | uniq -c
[ "$(grep -hc '^TASK' /tmp/remote.log)" -gt 0 ] || { echo "FAIL: no task ran on a remote worker"; exit 1; }
Rscript -e 'stopifnot(targets::tar_read(last) == 16 * 1e4, all(targets::tar_progress()$progress == "completed")); cat("PASS\n")'
