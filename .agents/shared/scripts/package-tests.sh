#!/usr/bin/env bash
# Installs an R package and runs its test files at the same time, each in a process of its own.
# usage: package-tests.sh <folder of the package> [test file without "test-" and ".R" ...]
set -uo pipefail
cd "$1" && shift || exit 1
logs=$(mktemp -d)
R CMD INSTALL --no-docs . >"$logs/install" 2>&1 || { tail -20 "$logs/install"; exit 1; }
if [ $# -eq 0 ]; then for f in tests/testthat/test-*.R; do f=${f##*/test-} && set -- "$@" "${f%.R}"; done; fi
for t in "$@"; do
  (
    begin=$SECONDS
    Rscript -e "testthat::test_local('.', load_package = 'installed', reporter = 'summary', stop_on_failure = FALSE, filter = '^$t\$')" >"$logs/$t" 2>&1
    echo "$t: $((SECONDS - begin)) s, $(grep -c '^── ' "$logs/$t") problems"
  ) &
done
wait
for t in "$@"; do
  ! grep -q '^── ' "$logs/$t" || { echo "=== $t" && sed -nE '/══ (Failed|Skipped|Warnings)/,$p' "$logs/$t" | grep -v '^$' | cut -c1-220 | head -45; }
done
rm -r "$logs"
