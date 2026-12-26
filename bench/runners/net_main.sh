#!/usr/bin/env bash
# Main side of the network probe: open one tunnel per method and write how to reach them.
set -euo pipefail
secret=$(openssl rand -hex 16) && echo "::add-mask::$secret"
start() { nohup "${@:2}" >"/tmp/$1.log" 2>&1 & }
start cf_ws cloudflared tunnel --no-autoupdate --http-host-header 127.0.0.1 --url http://127.0.0.1:5551
start cf_tcp cloudflared tunnel --no-autoupdate --url tcp://127.0.0.1:5552
start iroh dumbpipe listen-tcp --host 127.0.0.1:5553
start tailcat tailcat --verbose serve 5554
start plain python3 -m http.server 5560 --bind 0.0.0.0 --directory "$(mktemp -d)"
t0=$(date +%s%N)
await() { # await <method> <pattern>
  for _ in $(seq 150); do
    found=$(grep -oE "$2" "/tmp/$1.log" | head -1) && [ -n "$found" ] && break; sleep 0.2
  done
  echo "NET|$1|tunnel_ready_s|$(awk -v a="$t0" -v b="$(date +%s%N)" 'BEGIN {printf "%.1f", (b - a) / 1e9}')" >&2
  echo "$found"
}
host='[a-z0-9-]+\.trycloudflare\.com'
cf_ws=$(await cf_ws "$host") cf_tcp=$(await cf_tcp "$host") iroh=$(await iroh '(endpoint|node)[a-z0-9]{60,}') tailcat=$(await tailcat 'tc[A-Za-z0-9_-]{40,}')
echo "::add-mask::$tailcat"
jq -n --arg secret "$secret" --arg cf_ws "$cf_ws" --arg cf_tcp "$cf_tcp" --arg iroh "$iroh" --arg tailcat "$tailcat" \
  --arg private_ip "$(hostname -I | awk '{print $1}')" --arg public_ip "$(curl -s -m 5 https://api.ipify.org)" \
  '$ARGS.named' >rendezvous.json
jq 'map_values(length)' rendezvous.json
