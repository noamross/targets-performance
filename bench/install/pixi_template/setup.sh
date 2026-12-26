#!/usr/bin/env bash
# Install pixi, then R, the packages and Quarto from conda-forge. After this, `pixi run make` works.
# For networks that block the hosts of rig and Posit Package Manager.
set -euo pipefail
cd "$(dirname "$0")"
prefix=/usr/local/bin && [ -w $prefix ] || prefix=$HOME/.local/bin
mkdir -p "$prefix" && export PATH="$prefix:$PATH"
command -v pixi >/dev/null ||
  curl -fsSL "https://github.com/prefix-dev/pixi/releases/download/v0.87.0/pixi-$(uname -m)-unknown-linux-musl.tar.gz" | tar xz -C "$prefix"
# pixi has its own certificates. An agent's network proxy needs the system's.
export SSL_CERT_FILE=${SSL_CERT_FILE:-/etc/ssl/certs/ca-certificates.crt}
# So do programs from conda-forge that download, for the rest of a Claude session.
[ -z "${CLAUDE_ENV_FILE:-}" ] || echo "export SSL_CERT_FILE=$SSL_CERT_FILE" >>"$CLAUDE_ENV_FILE"
pixi install -q --frozen || pixi install -q --frozen # a download may fail once
