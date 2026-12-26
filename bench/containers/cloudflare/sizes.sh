#!/usr/bin/env bash
# Run one app at one Cloudflare instance size, with the CPU and memory limits from
# https://developers.cloudflare.com/containers/platform/limits/ and no swap.
# Prints: SIZE,<app>,<instance>,<vcpu>,<mib>,<workers>,<start_s>,<async4_s>,<latency_ms>,<peak_mib>,<result>
# Usage: sizes.sh <image> <app> <lite|basic|standard-1|standard-2|standard-3|standard-4> <port> [workers]
set -u
image=$1 app=$2 size=$3 port=$4
case $size in
  lite) cpu=0.0625 mib=256 ;; basic) cpu=0.25 mib=1024 ;; standard-1) cpu=0.5 mib=4096 ;;
  standard-2) cpu=1 mib=6144 ;; standard-3) cpu=2 mib=8192 ;; standard-4) cpu=4 mib=12288 ;;
esac
workers=${5:-4} name=cfsize-$app-$size-$port here=$(cd "$(dirname "$0")" && pwd)
now() { perl -MTime::HiRes=time -e 'printf "%.2f", time'; }
path=/ping; [ "$app" = shiny ] && path=/
t0=$(now)
docker run -d --name "$name" --cpus $cpu --memory ${mib}m --memory-swap ${mib}m -e WORKERS="$workers" \
  -p "$port:8080" "$image" .rvenv/bin/Rscript apps/serve.R "$app" 8080 >/dev/null
trap 'docker rm -f "$name" >/dev/null 2>&1' EXIT
start=
until [ "$(perl -e "print int($(now) - $t0)")" -ge 90 ]; do
  curl -fs -m 2 -o /dev/null "localhost:$port$path" && { start=$(perl -e "printf '%.1f', $(now) - $t0"); break; }
  [ "$(docker inspect -f '{{.State.Running}}' "$name")" = true ] || break
  sleep 0.2
done
peak() { docker exec "$name" cat /sys/fs/cgroup/memory.peak 2>/dev/null | awk '{printf "%.0f", $1 / 1048576}'; }
if [ -z "$start" ]; then
  why=$(docker inspect -f 'exit {{.State.ExitCode}} oom={{.State.OOMKilled}}' "$name")
  echo "SIZE,$app,$size,$cpu,$mib,$workers,,,,,did not start: $why"; exit
fi
out=$(timeout "${CLIENT_LIMIT:-40}" node "$here/../../apps/client.mjs" "$app" "http://localhost:$port" 2>&1)
get() { echo "$out" | awk -F'|' -v m="$1" '$3 == m {print $4}'; }
result=$(get result); [ -n "$result" ] || result="fail: no answer in ${CLIENT_LIMIT:-40} s"
oom=$(docker inspect -f '{{.State.OOMKilled}}' "$name"); [ "$oom" = true ] && result="$result (out of memory)"
echo "SIZE,$app,$size,$cpu,$mib,$workers,$start,$(get async4_s),$(get latency_during_async_ms),$(peak),$(echo "$result" | tr ',\n' ';;')"
