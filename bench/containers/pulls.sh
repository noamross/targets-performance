#!/usr/bin/env bash
# Time `docker pull` of public images of different sizes. Prints PULL|image|seconds|compressed_mb
set -uo pipefail
for image in "$@"; do
  mb=$(docker manifest inspect -v "$image" 2>/dev/null |
    jq '[if type == "array" then .[] else . end | select(.Descriptor.platform.architecture == "amd64")][0] | (.OCIManifest // .SchemaV2Manifest).layers | map(.size) | add / 1e6 | floor')
  t0=$(date +%s%N)
  docker pull -q "$image" >/dev/null || { echo "PULL|$image|failed|"; continue; }
  echo "PULL|$image|$(( ($(date +%s%N) - t0) / 1000000 ))e-3|$mb"
  docker rmi -f "$image" >/dev/null
done
