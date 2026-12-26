#!/bin/bash
# Install pandoc (inside Quarto 1), Quarto 1 and Quarto 2 (q2) without a
# package manager where possible. Prints FACT lines with time and size.
# Usage: docs_tools.sh [prefix]     default prefix: ~/.local
set -u
prefix=${1:-$HOME/.local}
QUARTO=${QUARTO_VERSION:-1.11.10} Q2=${Q2_VERSION:-2.0.55}
case $(uname -m) in x86_64) arch=amd64 ;; *) arch=arm64 ;; esac
mkdir -p "$prefix/bin" "$prefix/quarto" "$prefix/q2"
timed() {
  local start end
  start=$(date +%s.%N); "$@"; end=$(date +%s.%N)
  awk -v a="$start" -v b="$end" -v n="$1" 'BEGIN {printf "FACT|%s_install_s|%.1f\n", n, b - a}'
}
quarto1() {
  curl -fsSL "https://github.com/quarto-dev/quarto-cli/releases/download/v$QUARTO/quarto-$QUARTO-linux-$arch.tar.gz" |
    tar xz -C "$prefix/quarto" --strip-components=1
  ln -sf "$prefix/quarto/bin/quarto" "$prefix/bin/quarto"
  ln -sf "$(find "$prefix/quarto" -name pandoc -type f | head -1)" "$prefix/bin/pandoc"
}
quarto2() {
  curl -fsSL "https://github.com/quarto-dev/q2/releases/download/v$Q2/q2-$Q2-linux_$arch.tar.gz" |
    tar xz -C "$prefix/q2"
  ln -sf "$(find "$prefix/q2" -name q2 -type f | head -1)" "$prefix/bin/q2"
}
timed quarto1
timed quarto2
echo "FACT|quarto1_disk_mb|$(du -sm "$prefix/quarto" | cut -f1)"
echo "FACT|quarto2_disk_mb|$(du -sm "$prefix/q2" | cut -f1)"
echo "FACT|quarto1_runs|$("$prefix/bin/quarto" --version 2>&1 | tail -1 | cut -c1-100)"
echo "FACT|quarto2_runs|$("$prefix/bin/q2" --version 2>&1 | tail -1 | cut -c1-100)"
echo "FACT|pandoc_runs|$("$prefix/bin/pandoc" --version 2>&1 | head -1 | cut -c1-100)"
