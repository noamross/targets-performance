#!/usr/bin/env bash
# Time one install recipe in a fresh container, from nothing to a passing smoke
# test. Appends a CSV row to bench/install/results/on_the_fly.csv.
# Usage: bench/install/on_the_fly.sh <recipe> <set> <image> [cpus] [memory] [platform]
# Run one at a time: parallel runs share the network and skew each other.
set -euo pipefail
recipe=$1 set=$2 image=$3 cpus=${4:-2} mem=${5:-8g} platform=${6:-linux/arm64}
here=$(cd "$(dirname "$0")" && pwd)
out="$here/results/on_the_fly.csv"
mkdir -p "$(dirname "$out")"
[[ -f $out ]] || echo "recipe,set,arch,setup_s,r_s,pkgs_s,download_mb,disk_mb,smoke,image,cpus,memory,run_at" > "$out"
row=$(timeout "${LIMIT:-900}" docker run --rm --name "r-cloud-otf-$recipe-$set-$$" \
  --platform "$platform" --cpus "$cpus" --memory "$mem" --memory-swap "$mem" \
  -e RECIPE="$recipe" -e SET="$set" \
  -v "$here/recipes:/recipes:ro" -v "$here/sets:/sets:ro" -v "$here/../environments/smoke:/smoke:ro" \
  --entrypoint "" "$image" bash /recipes/_run.sh | grep '^ROW,' | cut -d, -f2-) || row="$recipe,$set,NA,NA,NA,NA,NA,NA,timeout_or_error"
echo "$row,$image,$cpus,$mem,$(date +%FT%H:%M)" | tee -a "$out"
