#!/usr/bin/env bash
# Download the package indexes that bench/install/coverage.R reads.
# Usage: bench/install/fetch_indexes.sh <index_dir>     (about 130 MB; writes only there)
# FreeBSD's list needs a tar that reads zstd (bsdtar, or GNU tar with zstd).
set -euo pipefail
dir=${1:?usage: fetch_indexes.sh <index_dir>}
mkdir -p "$dir"
cd "$dir"
get() { curl -fsSL --retry 3 --max-time 300 -o "$2" "$1"; }

get https://p3m.dev/cran/latest/src/contrib/PACKAGES.gz cran_src.gz &
get https://repo.r-wasm.org/bin/emscripten/contrib/4.6/PACKAGES.gz wasm.gz &
get https://r2u.stat.illinois.edu/ubuntu/dists/noble/main/binary-amd64/Packages.gz r2u_noble_amd64.gz &
get https://r2u.stat.illinois.edu/ubuntu/dists/noble/main/binary-all/Packages.gz r2u_noble_all.gz &
get http://archive.ubuntu.com/ubuntu/dists/noble/universe/binary-amd64/Packages.gz noble_universe.gz &
get https://conda.anaconda.org/conda-forge/linux-64/repodata.json.zst conda_linux64.zst &
get https://conda.anaconda.org/conda-forge/noarch/repodata.json.zst conda_noarch.zst &
get https://pkg.freebsd.org/FreeBSD:14:amd64/latest/packagesite.pkg freebsd14_packagesite.pkg &
wait

for f in conda_linux64 conda_noarch; do
  zstd -dcq "$f.zst" | jq -r '(.packages, ."packages.conda")[] | .name | select(startswith("r-"))'
done | sort -u > conda_r_names.txt
# The ones with a build for R 4.6, or that do not name a version of R
for f in conda_linux64 conda_noarch; do
  zstd -dcq "$f.zst" | jq -r '(.packages, ."packages.conda")[] | select(.name | startswith("r-"))
    | select([.depends[] | select(test("^r-base( |$)"))] | all(test(">=4.6,<|^r-base$"))) | .name'
done | sort -u > conda_r46_names.txt

echo "package,version" > freebsd_r_names.csv
tar -xOf freebsd14_packagesite.pkg packagesite.yaml |
  jq -r 'select(.name | startswith("R-cran-")) | [.name, .version] | @csv' >> freebsd_r_names.csv

wc -l conda_r_names.txt freebsd_r_names.csv
