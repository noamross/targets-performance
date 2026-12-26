#!/usr/bin/env bash
# Load R and one package set into a Dynamic Worker at run time, from files, with local wrangler.
# Usage: try.sh <set> [port]     sets: bench/wasm/edge/sets.json; needs `npm ci` in check/wasm
# Prints LOADER,<set>,<first_s>,<warm_s>,<result>
set -euo pipefail
set_name=$1 port=${2:-$((8000 + RANDOM % 1000))}
cd "$(dirname "$0")"
wasm=$(cd ../../../check/wasm && pwd)
field() { jq -r --arg s "$set_name" ".[\$s].$1" ../edge/sets.json; }
packages=$(field 'packages | join(" ")')
# shellcheck disable=SC2086
(cd "$wasm" && node build.mjs $packages >/dev/null)
rm -rf assets && mkdir assets
cp -R "$wasm/generated" "$wasm/worker.mjs" "$wasm/host.mjs" assets/
rm assets/generated/manifest.json # only for runtimes that read the files themselves
(cd assets && find . -type f | sed 's|^\./||' | jq -Rnc '[inputs]' >/tmp/modules.json && mv /tmp/modules.json modules.json)
log=$(mktemp)
WRANGLER_SEND_METRICS=false npx wrangler dev --local --port "$port" --inspector-port $((port + 1000)) \
  --show-interactive-dev-session=false >"$log" 2>&1 &
trap 'pkill -P $! 2>/dev/null || true' EXIT
for _ in $(seq 100); do grep -q 'Ready on' "$log" && break; sleep 0.2; done
ask() { curl -sS -m 60 -o answer.txt -w '%{time_total}' "localhost:$port/?set=$set_name" --data-binary "$(field code)"; }
first=$(ask) warm=$(ask)
[ "$(cat answer.txt)" = "$(field expect)" ] && result=ok || result="fail: $(head -c 160 answer.txt | tr ',\n' ';;')"
rm answer.txt
echo "LOADER,$set_name,$first,$warm,$result"
