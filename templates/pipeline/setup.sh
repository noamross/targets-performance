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

# GitHub shows the checksum of every file beside it on the release page.
checksums='
690c8554dbc41c64f7eb9690df9a7cc9280f6e074327e2832ad3961ff18a2c5d  rig-linux-x86_64-0.12.1.tar.gz
260ebc81d6c34efa43e94d28eed5f430eae04ac654b20799bc29506fece59cf1  rig-linux-aarch64-0.12.1.tar.gz
23e95cb200c729f2b3b73269da21cc6e01e8c267c072bb5a19c1977b87bf591c  quarto-1.11.10-linux-amd64.tar.gz
aec481379d209d2f26278caabebf099cd5d54ee571fe49038fe5481a79b94e45  quarto-1.11.10-linux-arm64.tar.gz
3909b12870df0b6a44e3f40376cd59aca373791c0abedd02dcbda7b136e4573c  air-x86_64-unknown-linux-gnu.tar.gz
73edf12b8c21f4499257ca8008e6ebbb039d7709891ecd01305d5c42d37c2654  air-aarch64-unknown-linux-gnu.tar.gz
5aba4e47baec90cecb4aa4fc11ab71ca3d177d0265b3d7b6fe8cc54b7965b6a9  jarl-x86_64-unknown-linux-gnu.tar.gz
f961bd8f42d3eaf2857f233f2198af1aed51325791ef99527830ead9ffa0838d  jarl-aarch64-unknown-linux-gnu.tar.gz'

# Download a GitHub release, compare its checksum, unpack it: get <path> <folder> [tar options]
get() {
  local file sum
  file=$(mktemp)
  if sum=$(grep "  ${1##*/}\$" <<<"$checksums") &&
    curl -fsSL --retry 3 "https://github.com/$1" -o "$file" &&
    sha256sum -c - <<<"${sum%% *}  $file" >/dev/null &&
    tar xzf "$file" -C "$2" "${@:3}"; then rm "$file"; else echo "Could not install $1"; return 1; fi
}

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
