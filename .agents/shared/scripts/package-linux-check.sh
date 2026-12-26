#!/usr/bin/env bash
# R CMD check --as-cran of an R package in a Linux container, with R and packages as actions/setup-r
# installs them. Takes one to three minutes. Needs Docker. usage: package-linux-check.sh <folder of the package>
set -uo pipefail
action=$(cd "$(dirname "$0")/../../../actions/setup-r" && pwd)
docker image inspect r-package-check >/dev/null 2>&1 || docker build -q -t r-package-check - >/dev/null <<'IMAGE'
FROM ubuntu:26.04
RUN apt-get update -qq && apt-get install -qq -y --no-install-recommends curl ca-certificates git libgomp1 sudo jq >/dev/null
IMAGE
docker run --rm -v "$(cd "$1" && pwd):/pkg:ro" -v "$action:/action:ro" r-package-check bash -c '
  export HOME=/root RUNNER_TEMP=/tmp/runner RUNNER_OS=Linux GITHUB_PATH=/tmp/path GITHUB_ENV=/tmp/env GITHUB_OUTPUT=/tmp/output DIR=/w R_VERSION="" PACKAGES=""
  case $(uname -m) in aarch64) export RUNNER_ARCH=ARM64 ;; *) export RUNNER_ARCH=X64 ;; esac
  mkdir -p $RUNNER_TEMP /check && touch $GITHUB_PATH $GITHUB_ENV $GITHUB_OUTPUT && cp -r /pkg /w && cp -r /action /a
  bash /a/setup.sh >/tmp/log 2>&1 || { echo "setup failed" && tail -25 /tmp/log && exit 1; }
  while read -r p; do PATH=$p:$PATH; done </tmp/path; set -a; . /tmp/env; set +a
  cd /check && R CMD build /w >/dev/null 2>&1 &&
    LANG=C.UTF-8 _R_CHECK_CRAN_INCOMING_=false R CMD check --no-manual --as-cran ./*.tar.gz 2>&1 | grep -vE "\.\.\. OK$|^\* (using|this|package)|^  |^\* R was"
  grep "^\[ FAIL" ./*.Rcheck/tests/testthat.Rout* | tail -1'
