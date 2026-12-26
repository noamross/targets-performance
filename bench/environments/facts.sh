#!/bin/bash
# Describe this machine as FACT lines.
echo "FACT|cpus|$(nproc)"
echo "FACT|cpu_model|$(awk -F': ' '/model name/ {print $2; exit}' /proc/cpuinfo)"
echo "FACT|mem_mb|$(awk '/MemTotal/ {printf "%d", $2 / 1024}' /proc/meminfo)"
echo "FACT|disk_free_gb|$(df -Pk / | awk 'NR == 2 {printf "%d", $4 / 1048576}')"
echo "FACT|shm_mb|$(df -Pk /dev/shm 2>/dev/null | awk 'NR == 2 {printf "%d", $2 / 1024}')"
echo "FACT|libc|$( (ldd --version 2>&1 || true) | head -1)"
echo "FACT|os|$(. /etc/os-release; echo "$PRETTY_NAME")"
for tool in R docker node aws gh jq zip git quarto pandoc gcc g++ gfortran cmake; do
  printf 'FACT|has_%s|%s\n' "$tool" "$(command -v "$tool" >/dev/null && echo yes || echo no)"
done
