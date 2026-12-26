#!/usr/bin/env bash
# Install packages that have no portable binary, one at a time, on a GitHub runner.
# Prints SRC|package|seconds|ok or fail|system packages added|last error line
set -uo pipefail
export RIG_MODE=user PATH="$HOME/.local/bin:$PATH"
mkdir -p "$HOME/.local"
curl -fsSL "https://github.com/r-lib/rig/releases/download/v0.12.1/rig-linux-$(uname -m)-0.12.1.tar.gz" | tar xz -C "$HOME/.local" bin/rig
rig add 4.6.2 --without-pak >/dev/null 2>&1
for package in "$@"; do
  work=$(mktemp -d) && cd "$work" || exit 1
  printf '[project]\nname = "one"\nversion = "0.1.0"\ntype = "project"\n\n[dependencies]\nR = ">= 4.6"\n%s = "*"\n\n[tool.rig]\nr-versions = ["4.6.2"]\n' "$package" >rproj.toml
  before=$(dpkg-query -f '.\n' -W | wc -l) t0=$SECONDS
  timeout 1500 rig proj sync >log 2>&1
  .rvenv/bin/Rscript -e "library($package)" >>log 2>&1 && result=ok || result=fail
  echo "SRC|$package|$((SECONDS - t0))|$result|$(($(dpkg-query -f '.\n' -W | wc -l) - before))|$([ $result = ok ] || grep -iE 'error' log | tail -1 | cut -c1-160)"
done
