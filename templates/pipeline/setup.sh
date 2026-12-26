#!/usr/bin/env bash
# Install rig and Quarto, then R and the packages in rproj.lock. After this, `rig run make` works.
# For GitHub Actions and for Claude and Copilot in the cloud. Skips what is already there.
#
# setup.sh        what the workflow needs
# setup.sh dev    also devtools, testthat, lintr, air and jarl, to work on the code
set -euo pipefail
[ "$(uname -s)" = Linux ] || { echo "On your computer, install rig and Quarto instead: see README.md" >&2; exit 1; }
exec >&2 # what a hook prints to stdout goes into Claude's context
cd "$(dirname "$0")"
arch=$(uname -m)
deb=amd64 && [ "$arch" = x86_64 ] || deb=arm64
prefix=/usr/local && [ -w $prefix ] || prefix=$HOME/.local
mkdir -p "$prefix/bin" && export PATH="$prefix/bin:$PATH"

# Unpack a GitHub release into a folder: get <path> <folder> [tar options]
get() { curl -fsSL --retry 3 "https://github.com/$1" | tar xz -C "$2" "${@:3}"; }

if ! command -v rig >/dev/null; then
  # Only bin/rig: the certificates in the archive would hide those of an agent's network proxy.
  get "r-lib/rig/releases/download/v0.12.1/rig-linux-$arch-0.12.1.tar.gz" "$prefix" bin/rig
  rig config set mode=user # R goes into the home folder and needs no system packages
fi
# Downloads while R installs. Without Quarto documents, delete this and the line with `wait`.
{ command -v quarto >/dev/null ||
  get "quarto-dev/quarto-cli/releases/download/v1.11.10/quarto-1.11.10-linux-$deb.tar.gz" "$prefix" --strip-components=1; } &
rig -q proj sync --frozen
wait $! # stops here if the Quarto download failed

[ "${1:-}" = dev ] && ! command -v jarl >/dev/null || exit 0 # jarl is the last one below
rig -q library add tools 2>/dev/null || true # it may exist
# Naming the platform gets portable binaries, which need no system packages either.
rig -q pkg install -l tools --platform "$arch-unknown-linux-gnu" devtools testthat lintr
get "posit-dev/air/releases/download/0.13.0/air-$arch-unknown-linux-gnu.tar.gz" "$prefix/bin" --strip-components=1
get "etiennebacher/jarl/releases/download/0.7.1/jarl-$arch-unknown-linux-gnu.tar.gz" "$prefix/bin" --strip-components=1
