#!/usr/bin/env bash
# Compressed (pull) size of public images, read from registry manifests.
# Nothing is pulled. Usage: bench/containers/image_sizes.sh > bench/containers/results/image_sizes.csv
set -uo pipefail

images=(
  rhub/r-minimal:4.6
  rocker/r-ver:4.6.2
  rocker/r2u:24.04
  rocker/r2u:26.04
  r-base:4.6.2
  posit/r-base:4.6-noble
  ghcr.io/r-lib/rig/ubuntu-24.04-release:latest
  ghcr.io/r-wasm/webr:v0.6.1
  ghcr.io/prefix-dev/pixi:latest
  nixos/nix:latest
  node:22-slim
  node:22-alpine
  debian:trixie-slim
  ubuntu:24.04
  gcr.io/distroless/cc-debian13:latest
  cgr.dev/chainguard/wolfi-base:latest
  busybox:glibc
  alpine:3.22
)

size_of() {
  local image=$1 arch=$2 repo digest raw
  repo=${image%:*}
  raw=$(docker buildx imagetools inspect --raw "$image" 2>/dev/null) || return 1
  digest=$(jq -r --arg a "$arch" \
    '.manifests[]? | select(.platform.architecture == $a and .platform.os == "linux") | .digest' \
    <<<"$raw" | head -1)
  if [[ -n $digest ]]; then
    raw=$(docker buildx imagetools inspect --raw "$repo@$digest" 2>/dev/null) || return 1
  elif [[ $arch != amd64 ]]; then
    return 1
  fi
  jq -r '[.layers[].size] | "\(add),\(length)"' <<<"$raw"
}
export -f size_of

row() {
  local out
  out=$(size_of "$1" "$2") || out="NA,NA"
  echo "$1,$2,${out:-NA,NA},$(date +%F)"
}
export -f row

echo "image,arch,compressed_bytes,layers,as_of"
for image in "${images[@]}"; do printf '%s amd64\n%s arm64\n' "$image" "$image"; done |
  xargs -P 6 -L 1 bash -c 'row "$0" "$1"' | sort
