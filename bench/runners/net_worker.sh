#!/usr/bin/env bash
# Worker side of the network probe: one mirai daemon per method.
set -uo pipefail
t0=$(date +%s%N)
until gh run download "$GITHUB_RUN_ID" -n "$RENDEZVOUS" -D rv 2>/dev/null; do sleep 1; done
echo "NET|rendezvous|wait_s|$((($(date +%s%N) - t0) / 1000000000))"
get() { jq -r ".$1" rv/rendezvous.json; }
echo "::add-mask::$(get secret)"; echo "::add-mask::$(get tailcat)"
for ip in private_ip public_ip; do
  curl -s -o /dev/null -m 4 "http://$(get $ip):5560/" && echo "NET|$ip|reachable|yes" || echo "NET|$ip|reachable|no"
done
nohup cloudflared access tcp --hostname "$(get cf_tcp)" --url 127.0.0.1:5552 >/tmp/cf_tcp.log 2>&1 &
nohup dumbpipe connect-tcp -vv --addr 127.0.0.1:5553 "$(get iroh)" >/tmp/iroh.log 2>&1 &
nohup tailcat --verbose forward "$(get tailcat)" 5554 >/tmp/tailcat.log 2>&1 &
sleep 2
# The tunnel can be open before R listens on the other side, so try until a daemon has lasted.
daemon() { # daemon <method> <R arguments of mirai::daemon()>
  local since
  while [ $SECONDS -lt 150 ]; do
    since=$SECONDS
    timeout 680 Rscript -e "mirai::daemon($2)" >"/tmp/daemon_$1.log" 2>&1
    [ $((SECONDS - since)) -lt 8 ] || break
    sleep 1
  done
  echo "daemon $1 ended after $((SECONDS - since)) s"; tail -2 "/tmp/daemon_$1.log"
}
daemon cf_ws "'wss://$(get cf_ws)/$(get secret)', tlscert = '/etc/ssl/certs/ca-certificates.crt'" &
daemon cf_tcp "'tcp://127.0.0.1:5552'" &
daemon iroh "'tcp://127.0.0.1:5553'" &
daemon tailcat "'tcp://127.0.0.1:5554'" &
if [ "${MODE:-}" = loss ]; then # look like a runner that disappears, then come back to report
  until [ "$(pgrep -fc 'mirai::daemon')" -ge 4 ]; do sleep 1; done
  sleep 30
  for chain in INPUT OUTPUT; do sudo iptables -I $chain ! -i lo -j DROP 2>/dev/null || sudo iptables -I $chain ! -o lo -j DROP; done
  echo "network cut at $(date +%T)"
  sleep 560
  for chain in INPUT OUTPUT; do sudo iptables -D $chain 1; done
fi
for pid in $(jobs -p | tail -4); do wait "$pid"; done
echo "--- iroh path"; grep -iE 'direct|relay|holepunch' /tmp/iroh.log | sed -E 's/[0-9a-f]{40,}/<key>/g' | cut -c1-300 | tail -12
echo "--- tailcat path"; grep -iE 'now using|derp|direct' /tmp/tailcat.log | cut -c1-240 | tail -12
