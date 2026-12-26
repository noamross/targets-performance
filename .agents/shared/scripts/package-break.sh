#!/usr/bin/env bash
# Do the tests notice a fault? Breaks a copy of an R package in one place, runs one test file against
# it and says which tests failed. None means that nothing tests this place.
# usage: package-break.sh <folder of the package> <file to change> <test file, as for package-tests.sh> <perl code>
#   package-break.sh ../crew.gha inst/helper.sh helper 's/\$GITHUB_SHA/x/'
set -uo pipefail
copy=$(mktemp -d)
trap 'rm -rf "$copy"' EXIT
git -C "$1" ls-files -z | (cd "$1" && xargs -0 tar cf -) | tar xf - -C "$copy"
cp "$copy/$2" "$copy/before"
perl -0pi -e "$4" "$copy/$2"
! cmp -s "$copy/before" "$copy/$2" || { echo "nothing changed: $4"; exit 1; }
mkdir "$copy/lib"
R CMD INSTALL --no-docs --library="$copy/lib" "$copy" >"$copy/log" 2>&1 || { echo "does not install any more: $4"; exit 1; }
cd "$copy" && R_LIBS=$copy/lib Rscript -e "testthat::test_local('.', load_package = 'installed', reporter = 'summary', stop_on_failure = FALSE, filter = '^$3\$')" >"$copy/log" 2>&1
echo "$4: $(grep -c '^── [0-9]' "$copy/log") failures: $(grep '^── [0-9]' "$copy/log" | sed -E 's/^.*\): //' | cut -c1-60 | sort -u | paste -sd'|' -)"
