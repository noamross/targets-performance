#!/usr/bin/env bash
# Open a tunnel to port 5555 of this runner. Writes its address to rendezvous.txt and $GITHUB_ENV.
# Opens another one if the first does not work, because some names of Cloudflare never do.
# Usage: host.sh cloudflare|tailcat|iroh. TUNNEL_WAIT is the time limit of each step in seconds.
set -euo pipefail
case $1 in
cloudflare)
  tunnel=(cloudflared tunnel --no-autoupdate --url tcp://127.0.0.1:5555)
  pattern='[a-z0-9-]+\.trycloudflare\.com'
  ;;
tailcat)
  tunnel=(tailcat --verbose serve 5555)
  pattern='tc[A-Za-z0-9_-]{40,}'
  ;;
iroh)
  tunnel=(dumbpipe listen-tcp --host 127.0.0.1:5555)
  pattern='(endpoint|node)[a-z0-9]{60,}'
  ;;
esac
in_time() { # repeat a command until it succeeds or the time is over
  local end=$((SECONDS + ${TUNNEL_WAIT:-30}))
  until "$@"; do
    [ $SECONDS -lt $end ] || return 1
    sleep 0.2
  done
}
has_address() { address=$(grep -oE "$pattern" /tmp/tunnel.log | head -1); }
# Who asks for a new name too early is told for a minute that it does not exist.
name_works() {
  [[ $address != *.trycloudflare.com ]] || curl -fsS -m 5 -H 'accept: application/dns-json' \
    "https://cloudflare-dns.com/dns-query?name=$address&type=A" | jq -e .Answer >/dev/null
}
for try in 1 2 3; do
  address=
  nohup "${tunnel[@]}" >/tmp/tunnel.log 2>&1 &
  if in_time has_address && echo "::add-mask::$address" && in_time name_works; then
    echo "ADDRESS=$address" >>"$GITHUB_ENV"
    echo "$address" >rendezvous.txt
    exit 0
  fi
  echo "::warning::Try $try: the tunnel did not work. ${address:-It has no address.}"
  tail -5 /tmp/tunnel.log
  kill $!
done
exit 1
