#!/bin/bash
# Test the pipeline for each renderer, with and without crew workers.
# Usage: run.sh <Rscript>       COMBOS="quarto:1 quarto:3 q2:1 q2:3" to choose
here=$(cd "$(dirname "$0")" && pwd)
export PATH="$(dirname "$1"):$PATH"
for combo in ${COMBOS:-quarto:1 quarto:3 q2:1 q2:3}; do
  dir=$(mktemp -d)
  cp -R "$here/." "$dir" && cd "$dir" || exit 1
  WF_RENDERER=${combo%%:*} NPROC=${combo##*:} timeout 180 "$1" check.R 2>/tmp/wf.err | grep '^WF|' ||
    { echo "WF|${combo%%:*}|${combo##*:}|crash||$(grep -v '^$' /tmp/wf.err | tail -2 | tr '\n|' '  ' | cut -c1-220)"; }
done
