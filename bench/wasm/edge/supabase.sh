#!/usr/bin/env bash
# Run the current kit in Supabase's edge runtime with the hosted limits (256 MB, 2 s of CPU).
# Usage: supabase.sh <set>     prints EDGE|supabase|<version>|kit|<set>|start_s|call_s||cpu 2 s|result
set -euo pipefail
set=$1 here=$(cd "$(dirname "$0")" && pwd) version=v1.84.1 port=$((9000 + RANDOM % 900))
code=$(jq -r --arg s "$set" '.[$s].code' "$here/sets.json")
id=$(docker run -d -v "$here/../../../check/wasm:/wasm:ro" -p "$port:9000" "supabase/edge-runtime:$version" \
  start --main-service /wasm/supabase/main -p 9000)
trap 'docker rm -f "$id" >/dev/null' EXIT
sleep 3
ask() { curl -s -m 60 -o /tmp/answer.json -w '%{time_total}' "localhost:$port/" -d "$1"; }
start=$(ask 'invisible()')
call=$(ask "suppressPackageStartupMessages({ $code })")
answer=$(jq -r .answer /tmp/answer.json 2>/dev/null || grep -o 'exceeded its resource limits' /tmp/answer.json | head -1)
expect=$(jq -r --arg s "$set" '.[$s].expect' "$here/sets.json")
echo "EDGE|supabase|$version|kit|$set|$start|$call|||$([ "$answer" = "$expect" ] && echo ok || echo "fail: $answer")|256m|supabase"
