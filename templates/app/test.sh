#!/usr/bin/env bash
# Build the image, serve the API and the app, and check their answers. Needs Docker and curl.
set -euo pipefail
cd "$(dirname "$0")"
image=r-anywhere-app-test
ids=()
body=$(mktemp) slow=$(mktemp)
trap 'rm -f "$body" "$slow"; [ ${#ids[@]} -eq 0 ] || docker rm -f "${ids[@]}" >/dev/null' EXIT
fail() { echo "FAIL: $*" >&2; exit 1; }

# start <api|app> <path>: run a container on a free port, set id and url, wait for an answer
start() {
  id=$(docker run -d -p 127.0.0.1::8080 -e SERVE="$1" "$image")
  ids+=("$id")
  url=http://$(docker port "$id" 8080 | head -n 1)
  for _ in $(seq 150); do
    curl -fs -m 2 -o /dev/null "$url$2" && return
    sleep 0.2
  done
  docker logs "$id" >&2
  fail "$1 did not start"
}

# expect <path> <status> <text in the body>
expect() {
  local status
  status=$(curl -s -m 10 -o "$body" -w '%{http_code}' "$url$1") || true
  if [ "$status" != "$2" ] || ! grep -qF -- "$3" "$body"; then
    fail "$1 gave $status $(head -c 200 "$body"), expected $2 with $3"
  fi
  echo "ok: $2 $1"
}

# stop: SIGTERM must end the container well before Docker kills it at 10 s
stop() {
  local from=$SECONDS
  docker stop "$id" >/dev/null
  [ $((SECONDS - from)) -lt 5 ] || fail "docker stop took $((SECONDS - from)) s"
  echo "ok: stopped"
}

docker build -q -t "$image" . >/dev/null

start api /ping
[ "$(docker exec "$id" id -u)" != 0 ] || fail "the server runs as root"
expect /ping 200 '"ok":true'
expect '/slope?species=Gentoo' 200 '"grams_per_mm":'
expect '/slope?species=Dodo' 400 'species must be one of'
expect /slow 400 'species must be one of'
curl -fs -m 30 -o "$slow" "$url/slow?species=Adelie" &
pid=$!
sleep 0.5
expect /ping 200 '"ok":true'
kill -0 "$pid" 2>/dev/null || fail "the slow request ended too early to test anything"
wait "$pid" || fail "/slow failed"
grep -qF '"species":"Adelie"' "$slow" || fail "/slow gave $(cat "$slow")"
echo "ok: /ping answered while /slow ran"
stop

start app /
expect / 200 'Run the slow task'
stop
