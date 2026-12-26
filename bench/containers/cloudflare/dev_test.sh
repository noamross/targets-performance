#!/usr/bin/env bash
# Run the whole project with local wrangler dev: three apps through the Worker, then the
# targets job twice. Prints DEV,<app>,<first_response_s>,<async4_s>,<latency_ms>,<result> and JOB lines.
# To test a deployed Worker instead: dev_test.sh https://<name>.<account>.workers.dev
set -u
cd "$(dirname "$0")" || exit 1
base=${1:-}
now() { perl -MTime::HiRes=time -e 'printf "%.2f", time'; }
if [ -z "$base" ]; then
  base=http://localhost:8790
  [ "$(uname -m)" = arm64 ] && export WRANGLER_DOCKER_BIN=$PWD/native-docker.sh
  log=$(mktemp)
  WRANGLER_SEND_METRICS=false npx wrangler dev --local --port 8790 --inspector-port 9390 \
    --show-interactive-dev-session=false >"$log" 2>&1 &
  trap 'kill $! 2>/dev/null; wait 2>/dev/null' EXIT
  for _ in $(seq 600); do grep -q 'Ready on' "$log" && break; kill -0 $! 2>/dev/null || break; sleep 0.5; done
  grep -q 'Ready on' "$log" || { tail -30 "$log"; exit 1; }
fi
for app in plumber plumber2 shiny; do
  path=ping; [ $app = shiny ] && path=
  t0=$(now)
  code=$(curl -sS -m 90 -o /dev/null -w '%{http_code}' "$base/$app/$path")
  first=$(perl -e "printf '%.1f', $(now) - $t0")
  out=$(timeout 60 node ../../apps/client.mjs $app "$base/$app" 2>&1)
  get() { echo "$out" | awk -F'|' -v m="$1" '$3 == m {print $4}'; }
  echo "DEV,$app,$first,$(get async4_s),$(get latency_during_async_ms),$code $(get result)"
done
for run in first second; do
  curl -sS -m 120 -X POST -w ' %{time_total}\n' "$base/job" | sed "s/^/JOB,$run,/"
done
