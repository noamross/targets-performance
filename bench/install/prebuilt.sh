#!/usr/bin/env bash
# One package set on a fresh GitHub runner: install it, install it again from rig's download
# cache, unpack it from an archive, and build it into an image.
# Usage: prebuilt.sh <set>    prints PRE|set|way|seconds|transfer_mb|disk_mb
set -euo pipefail
name=$1 here=$(cd "$(dirname "$0")" && pwd)
export RIG_MODE=user PATH="$HOME/.local/bin:$PATH"
work=$(mktemp -d); cd "$work"
iface=$(awk '$2 == "00000000" {print $1; exit}' /proc/net/route)
rx() { awk -v i="$iface:" '$1 == i {print $2}' /proc/net/dev; }
mb() { du -sm "$@" | awk '{s += $1} END {print s}'; }
measure() { # measure <way> <command...>
  local way=$1 t0 rx0; shift
  t0=$(date +%s%N) rx0=$(rx)
  "$@" >"$work/$way.log" 2>&1 || { echo "PRE|$name|$way|failed||"; tail -5 "$work/$way.log" >&2; return 0; }
  echo "PRE|$name|$way|$(( ($(date +%s%N) - t0) / 1000000 ))e-3|$(( ($(rx) - rx0) / 1000000 ))|${disk:+$(eval "$disk")}"
}
mkdir -p "$HOME/.local/bin"
curl -fsSL "https://github.com/r-lib/rig/releases/download/v0.12.1/rig-linux-$(uname -m)-0.12.1.tar.gz" | tar xz -C "$HOME/.local" bin/rig
mkdir project && cp "$here/sets/$name"/rproj.* project/ && cd project
R=$HOME/.local/share/rig/r/4.6.2
disk='mb $R' measure install_r rig add 4.6.2 --without-pak
disk='mb .rvenv' measure install_packages rig proj sync --frozen
.rvenv/bin/Rscript -e 'pkgs <- setdiff(rownames(installed.packages(".rvenv/lib")), "rvenv")
  bad <- Filter(\(p) !requireNamespace(p, quietly = TRUE), pkgs)
  cat("LOAD|", length(pkgs), "|", length(bad), "|", bad, "\n", sep = " ")' 2>/dev/null | grep LOAD || echo "LOAD failed"
rm -rf "$work/project/.rvenv"
disk='' measure install_from_cache rig proj sync --frozen
pack() { tar c -C / "${R#/}" "${work#/}/project/.rvenv" | zstd -q -T0 -3 >"$work/env.tar.zst"; }
disk='mb $work/env.tar.zst' measure pack pack
mkdir "$work/out"
unpack() { zstd -dc "$work/env.tar.zst" | tar x -C "$work/out"; }
disk='mb $work/out' measure unpack unpack
cat >Dockerfile <<'D'
FROM debian:trixie-slim
RUN apt-get update && apt-get install -y --no-install-recommends curl ca-certificates && rm -rf /var/lib/apt/lists/*
WORKDIR /app
COPY rproj.toml rproj.lock ./
RUN curl -fsSL https://github.com/r-lib/rig/releases/download/v0.12.1/rig-linux-$(uname -m)-0.12.1.tar.gz | tar xz -C /usr/local bin/rig \
  && rig config set mode=user && rig add 4.6.2 --without-pak && rig proj sync --frozen && rig cache clean
D
printf '.rvenv\n' >.dockerignore
disk='' measure build_image docker build -q --no-cache -t "pre-$name" .
echo "PRE|$name|image_gzip||$(docker save "pre-$name" | gzip -1 | wc -c | awk '{printf "%d", $1 / 1e6}')|$(docker run --rm "pre-$name" du -xsm / 2>/dev/null | cut -f1)"
