#!/bin/bash
# Runs inside a fresh container or CI runner: times one recipe and prints one
# CSV row. Env: RECIPE, SET, WORK (default /work), DISK (du in a container, df
# on a runner). Needs /recipes, /sets and /smoke.
set -uo pipefail
# shellcheck disable=SC1090
source "/recipes/$RECIPE.sh"
WORK=${WORK:-/work}
mkdir -p "$WORK" && cd "$WORK" || exit 1

now() { date +%s.%N; }
# Only the default-route interface: runners also have bridges that double count.
iface=$(awk '$2 == "00000000" {print $1; exit}' /proc/net/route)
rx_mb() { awk -v i="$iface:" '$1 == i {printf "%.1f", $2 / 1e6}' /proc/net/dev; }
disk_mb() {
  if [ "${DISK:-du}" = df ]; then df -m / | awk 'NR == 2 {print $3}'; else du -sxm / 2>/dev/null | cut -f1; fi
}
stage() {
  local t0 t1
  t0=$(now)
  "$1" >"/tmp/$1.log" 2>&1 || tail -25 "/tmp/$1.log" >&2
  t1=$(now)
  awk -v a="$t0" -v b="$t1" 'BEGIN {printf "%.1f", b - a}'
}

# What tools may have kept from an earlier install. Must be next to nothing.
caches=("$HOME"/.cache/{rig,R,rv,rattler} "$HOME/.local/share/renv")
echo "FACT|cpus|$(nproc)"
echo "FACT|filesystem|$(stat -f -c %T "$WORK")"
echo "FACT|cache_before_mb|$(du -smc "${caches[@]}" 2>/dev/null | tail -1 | cut -f1)"
d0=$(disk_mb)
rx0=$(rx_mb)
t_setup=$(stage setup)
t_r=$(stage install_r)
t_pkgs=$(stage install_pkgs)
rx=$(awk -v a="$rx0" -v b="$(rx_mb)" 'BEGIN {printf "%.1f", b - a}')
d1=$(disk_mb)
echo "FACT|flush_s|$(stage sync)" # the files may still be in memory
export -f run_r
bash -c 'run_r /smoke/_links.R' 2>/dev/null | grep '^FACT'
smoke=$(timeout 240 bash -c 'run_r "/smoke/$SET.R"' 2>/tmp/smoke.log | tail -1)
[ -n "$smoke" ] || { smoke="FAILED"; tail -15 /tmp/smoke.log >&2; }
grep -h MISSING /tmp/install_pkgs.log >&2 2>/dev/null
echo "ROW,$RECIPE,$SET,$(uname -m),$t_setup,$t_r,$t_pkgs,$rx,$((d1 - d0)),$smoke"
