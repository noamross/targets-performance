#!/usr/bin/env bash
# Run R in Node, Deno and Bun containers under a memory limit.
# Usage: runtimes.sh <set> <memory> [runtime ...]     needs `npm ci` in check/wasm
# Runtimes: node node-default deno deno-default bun. Prints the EDGE| lines of try.mjs with the
# runtime as named here and the memory limit added. Starts in /tmp because webR's package
# downloads write to the current folder.
set -uo pipefail
set=$1 memory=$2; shift 2
here=$(cd "$(dirname "$0")" && pwd)
runtimes=("$@"); [ $# -gt 0 ] || runtimes=(node deno bun)
packages=$(jq -r --arg s "$set" '.[$s].packages | join(" ")' "$here/sets.json")
# shellcheck disable=SC2086
(cd "$here/../../../check/wasm" && node build.mjs $packages >/dev/null) || exit 1
for runtime in "${runtimes[@]}"; do
  case $runtime in
    # Without --liftoff-only, V8 needs over 1 GB to compile R.
    node) image=node:24-slim cmd=(node --liftoff-only) ;;
    node-default) image=node:24-slim cmd=(node) ;;
    deno) image=denoland/deno:latest cmd=(deno run -A --node-modules-dir=manual --v8-flags=--liftoff-only) ;;
    deno-default) image=denoland/deno:latest cmd=(deno run -A --node-modules-dir=manual) ;;
    bun) image=oven/bun:latest cmd=(bun run) ;;
  esac
  for way in kit npm; do
    out=$(docker run --rm --entrypoint "" --cpus 2 --memory "$memory" --memory-swap "$memory" \
      -v "$here/../../..:/repo:ro" -w /tmp -e DENO_DIR=/tmp/deno "$image" \
      timeout 90 "${cmd[@]}" /repo/bench/wasm/edge/try.mjs "$way" "$set" 2>&1)
    code=$?
    line=$(grep '^EDGE|' <<<"$out" | tail -1)
    [ -n "$line" ] || line="EDGE|$runtime||$way|$set|||||$([ $code = 137 ] && echo "out of memory" || echo "exit $code: $(tail -1 <<<"$out" | cut -c1-120)")"
    echo "$line|$memory|$runtime"
  done
done
