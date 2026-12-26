#!/usr/bin/env bash
# Install pixi, the environment in pixi.lock and Quarto 2. Uses only GitHub and conda-forge.
set -euo pipefail
cd "$(dirname "$0")"
prefix=/usr/local && [ -w $prefix ] || prefix=$HOME/.local
mkdir -p "$prefix/bin" && export PATH="$prefix/bin:$PATH"
curl -fsSL "https://github.com/prefix-dev/pixi/releases/download/v0.87.0/pixi-$(uname -m)-unknown-linux-musl.tar.gz" |
  tar xz -C "$prefix/bin"
# pixi has its own certificates. An agent's network proxy needs the system's.
export SSL_CERT_FILE=${SSL_CERT_FILE:-/etc/ssl/certs/ca-certificates.crt}
# So do programs from conda-forge that download, for the rest of a Claude session.
[ -z "${CLAUDE_ENV_FILE:-}" ] || echo "export SSL_CERT_FILE=$SSL_CERT_FILE" >>"$CLAUDE_ENV_FILE"
pixi install -q --frozen || pixi install -q --frozen # a download may fail once
bash ../docs_tools.sh "$prefix/q2-tools" && ln -sf "$prefix/q2-tools/bin/q2" "$prefix/bin/q2"
