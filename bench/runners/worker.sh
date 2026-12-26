#!/usr/bin/env bash
# Join the pool of another runner and work until its R session ends or there is nothing to do.
#   CALL        shell command that starts one worker, which dials 127.0.0.1:5555
#   ADDRESS     trycloudflare.com host name, tailcat address or dumbpipe ticket of the main runner
#   PARENT      workflow run of the main runner, to stop trying when its job has ended
#   PROCESSES   number of workers; JOB_STARTED time stamp
set -uo pipefail
export PATH=${RUNNER_TEMP:-/tmp}/tunnel-tools:$PATH
ready=$(date +%s.%N)
case $ADDRESS in
tc*) tailcat --verbose forward "$ADDRESS" 5555 >/tmp/tunnel.log 2>&1 & ;;
*.trycloudflare.com) cloudflared access tcp --hostname "$ADDRESS" --url 127.0.0.1:5555 >/tmp/tunnel.log 2>&1 & ;;
*) dumbpipe connect-tcp --addr 127.0.0.1:5555 "$ADDRESS" >/tmp/tunnel.log 2>&1 & ;;
esac
until (exec 3<>/dev/tcp/127.0.0.1/5555) 2>/dev/null; do sleep 0.1; done
main_status() { gh api "repos/$GITHUB_REPOSITORY/actions/runs/$PARENT/jobs" --jq '.jobs[] | select(.name == "main") | .status'; }
# The tunnel is open before R listens behind it. R ends with status 1 if it cannot connect.
work() {
  local status try=0
  while true; do
    bash -c "$CALL"; status=$?
    [ $status = 1 ] || return $status
    try=$((try + 1)) && echo "WORKER_RETRY|$try"
    [ $((try % 5)) != 0 ] || [ "$(main_status)" != completed ] || return 1
    sleep 1
  done
}
pids=()
for _ in $(seq "$PROCESSES"); do work & pids+=($!); done
ended=()
for pid in "${pids[@]}"; do wait "$pid"; ended+=($?); done
sed "s/$ADDRESS/ADDRESS/g" /tmp/tunnel.log | grep -E 'ERR|error' | tail -5
awk -v a="$JOB_STARTED" -v b="$ready" -v c="$(date +%s.%N)" -v s="${ended[*]}" \
  'BEGIN {printf "WORKER|status %s|setup %.0f s|worked %.0f s\n", s, b - a, c - b}'
