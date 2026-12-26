#!/usr/bin/env bash
# Install everything the probes in capabilities.R need, the way the template does.
set -euo pipefail
cd "$(dirname "$0")/../../.."
cp templates/pipeline/setup.sh bench/install/sets/full/
bash bench/install/sets/full/setup.sh dev
prefix=$(dirname "$(dirname "$(command -v rig || echo "$HOME/.local/bin/rig")")")
bash bench/install/docs_tools.sh "$prefix"
curl -fsSL "https://github.com/jolars/panache/releases/download/v3.21.1/panache-$(uname -m)-unknown-linux-gnu.tar.gz" |
  tar xz -C "$prefix/bin" ./panache
