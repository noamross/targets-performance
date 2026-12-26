#!/usr/bin/env bash
# Run R in AWS's own Lambda image for Node, with a memory limit and a read-only code folder.
# Usage: lambda.sh <memory MB>     build the kit first (check/wasm/build.mjs)
# Prints EDGE|lambda|<image>|kit|<call>|start_s|call_s|...|rss_mb|answer|memory
set -euo pipefail
memory=$1 here=$(cd "$(dirname "$0")" && pwd) image=public.ecr.aws/lambda/nodejs:24 port=$((9000 + RANDOM % 900))
# Lambda gives one CPU per 1,769 MB.
id=$(docker run -d --read-only --tmpfs /tmp --cpus "$(awk -v m="$memory" 'BEGIN {printf "%.2f", m / 1769}')" \
  --memory "${memory}m" --memory-swap "${memory}m" -e AWS_LAMBDA_FUNCTION_MEMORY_SIZE="$memory" \
  -e AWS_LAMBDA_FUNCTION_TIMEOUT=60 -v "$here/../../..:/var/task:ro" -p "$port:8080" "$image" bench/wasm/edge/lambda.handler)
trap 'docker rm -f "$id" >/dev/null' EXIT
sleep 1
task='suppressPackageStartupMessages(library(dplyr)); cat(nrow(summarise(group_by(mtcars, cyl), m = mean(mpg))))'
for code in 'R.version.string' "$task" "$task"; do
  t0=$(perl -MTime::HiRes=time -e 'print time')
  out=$(curl -s -m 60 "localhost:$port/2015-03-31/functions/function/invocations" -d "$(jq -nc --arg code "$code" '{$code}')") || out='{"answer":"no answer"}'
  s=$(perl -MTime::HiRes=time -e 'printf "%.2f", time - $ARGV[0]' "$t0")
  echo "EDGE|lambda|nodejs24|kit|${code:0:20}|$s|$(jq -r '[.ms, .rss_mb, .answer // .errorMessage] | join("|")' <<<"$out")|${memory}m"
done
