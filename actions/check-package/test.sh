#!/usr/bin/env bash
# Does check.sh fail when it should? Checks variants of templates/package at the same time.
# Needs R with the packages of that template.
set -uo pipefail
here=$(cd "$(dirname "$0")" && pwd)
work=$(mktemp -d)
trap 'rm -rf "$work"' EXIT

# variant <name> [file text]...: a copy of the template with lines added to its files
variant() {
  local folder=$work/$1
  cp -R "$here/../../templates/package" "$folder"
  shift
  while [ $# -gt 0 ]; do echo "$2" >>"$folder/$1" && shift 2; done
}
variant good
variant noted R/slopes.R 'unknown <- function() nowhere'
variant undocumented R/slopes.R 'more <- function() 1' NAMESPACE 'export(more)'
variant failing tests/testthat/test-slopes.R 'test_that("one fails", expect_true(FALSE))'
variant unbuildable DESCRIPTION 'Imports: again'

# try <variant> <error-on> <exit status> <pattern in the status>
try() {
  local out=$work/$1-$2
  mkdir "$out"
  RUNNER_OS=${RUNNER_OS:-Test} RUNNER_TEMP=$out GITHUB_OUTPUT=$out/output GITHUB_STEP_SUMMARY=$out/summary \
    DIR=$work/$1 ERROR_ON=$2 bash "$here/check.sh" >"$out/log" 2>&1
  local got=$?
  if [ $got = "$3" ] && grep -qsE "^status=$4\$" "$out/output" || { [ -z "$4" ] && [ $got != 0 ]; }; then
    echo "ok    $1, error-on $2: $(cat "$out/output" 2>/dev/null)"
  else
    echo "FAIL  $1, error-on $2: exit $got, $(cat "$out/output" 2>/dev/null)" && tail -20 "$out/log"
  fi
}
{
  try good note 0 OK &
  try noted note 1 '1 NOTE' &
  try noted warning 0 '1 NOTE' &
  try undocumented warning 1 '1 WARNING' &
  try undocumented error 0 '1 WARNING' &
  try failing error 1 '1 ERROR' &
  try unbuildable error 1 '' &
  try good wrong 1 OK &
  wait
} | tee "$work/results"
! grep -q FAIL "$work/results"
