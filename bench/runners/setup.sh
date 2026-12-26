#!/usr/bin/env bash
# Install rig, R and the locked packages of a project on a GitHub runner, and put R on PATH.
# Usage: setup.sh [project folder]
set -euo pipefail
cd "${1:-$(dirname "$0")/..}"
prefix=/usr/local && [ -w $prefix ] || prefix=$HOME/.local
mkdir -p "$prefix/bin" && export PATH="$prefix/bin:$PATH"
curl -fsSL --retry 3 "https://github.com/r-lib/rig/releases/download/v0.12.1/rig-linux-$(uname -m)-0.12.1.tar.gz" |
  tar xz -C "$prefix" bin/rig
rig config set mode=user
rig -q proj sync --frozen
printf '%s\n' "$prefix/bin" "$PWD/.rvenv/bin" >>"${GITHUB_PATH:-/dev/null}"
echo "CPU|$(lscpu | sed -n 's/^Model name: *//p' | head -1)"
