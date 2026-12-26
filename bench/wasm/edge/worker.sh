#!/usr/bin/env bash
# Build one package set as a Cloudflare Worker, serve it with local workerd, and print a CSV row:
#   set,packages,bundle_mib,cold_s,first_call_s,warm_s,r_memory_mib,js_memory_mib,result
# Usage: worker.sh <set> <port> [workdir]     sets are in sets.json
set -u
here=$(cd "$(dirname "$0")" && pwd); set_name=$1 port=$2 dir=${3:-$(mktemp -d)}/$1
wasm=$here/../../../check/wasm
mkdir -p "$dir"; cp "$wasm"/*.mjs "$wasm"/wrangler.jsonc "$dir"
ln -sfn "$(realpath "$wasm")/node_modules" "$dir/node_modules"; cd "$dir" || exit 1
field() { node -p "const s = require('$here/sets.json')['$set_name']; [].concat(s['$1']).join(' ')"; }
build=$(timeout 60 node build.mjs $(field packages) 2>build.err | tail -1)
case $build in {*) ;; *) echo "$set_name,,,,,,,,build failed: $(grep -m1 Error build.err | tr ',' ';' | cut -c1-120)"; exit;; esac
json() { node -p "JSON.parse(process.argv[1])['$1']" "$build"; }
WRANGLER_SEND_METRICS=false npx wrangler dev --local --port "$port" --inspector-port $((port + 500)) \
  --show-interactive-dev-session=false >dev.log 2>&1 &
trap 'pkill -P $! 2>/dev/null; kill $! 2>/dev/null' EXIT
for _ in $(seq 100); do grep -q 'Ready on' dev.log && break; sleep 0.2; done
ask() { curl -sS -m 40 -o "$1" -w '%{time_total}' "localhost:$port/" --data-binary "$2"; }
cold=$(ask cold.txt 'invisible()')
first=$(ask first.txt "$(field code)")
warm=$(ask warm.txt "$(field code)")
memory=$(curl -sS -m 5 "localhost:$port/memory" | node -p 'JSON.parse(require("fs").readFileSync(0)).r_memory_bytes / 2 ** 20')
[ "$(cat first.txt)" = "$(field expect)" ] && result=ok || result="fail: $(tail -c 160 first.txt | tr ',\n' ';;')"
echo "$set_name,$(json packages),$(json bundle_mib),$cold,$first,$warm,$(printf %.1f "$memory"),$(node heap.mjs $((port + 500))),$result"
