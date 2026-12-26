#!/usr/bin/env bash
# Download the tunnel programs that the network probe compares, or only the one for an address.
# Usage: net_tools.sh [address]
set -euo pipefail
arch=$(uname -m); deb=amd64 && [ "$arch" = x86_64 ] || deb=arm64
bin=${RUNNER_TEMP:-/tmp}/tunnel-tools && mkdir -p "$bin" && echo "$bin" >>"$GITHUB_PATH"
get() { curl -fsSL --retry 3 "$1"; }
cloudflared() { get "https://github.com/cloudflare/cloudflared/releases/download/2026.12.2/cloudflared-linux-$deb" >"$bin/cloudflared"; }
tailcat() { get "https://github.com/tailscale/tailcat/releases/download/v0.8.0/tailcat_0.8.0_linux_$deb.tar.gz" | tar xz -C "$bin" tailcat; }
dumbpipe() { get "https://github.com/n0-computer/dumbpipe/releases/download/v0.40.4/dumbpipe-v0.40.4-linux-$([ "$deb" = amd64 ] && echo x86_64 || echo aarch64).tar.gz" | tar xz -C "$bin"; }
tailscale() { get "https://pkgs.tailscale.com/stable/tailscale_1.106.6_$deb.tgz" | tar xz -C "$bin" --strip-components=1 --wildcards '*/tailscale'; }
case ${1:-all} in
  all) cloudflared & tailcat & dumbpipe & tailscale & wait ;;
  tc* | tailcat) tailcat ;;
  endpoint* | node* | iroh) dumbpipe ;;
  *) cloudflared ;;
esac
chmod +x "$bin"/*
