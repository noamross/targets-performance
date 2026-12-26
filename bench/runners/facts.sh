#!/usr/bin/env bash
# Print hardware, disk, region and NAT facts of this runner as FACT|name|value lines.
set -uo pipefail
fact() { echo "FACT|$1|$2"; }
fact cpus "$(nproc --all)"
fact cpu_model "$(lscpu | sed -n 's/^Model name: *//p' | head -1)"
fact threads_per_core "$(lscpu | sed -n 's/^Thread(s) per core: *//p')"
fact siblings "$(lscpu -e=CPU,CORE 2>/dev/null | tail -n +2 | awk '{printf "%s:%s ", $1, $2}')"
fact memory_mb "$(free -m | awk 'NR == 2 {print $2}')"
fact disk_free_gb "$(df -BG --output=avail "$GITHUB_WORKSPACE" | tail -1 | tr -dc 0-9)"
fact mnt_free_gb "$(df -BG --output=avail /mnt 2>/dev/null | tail -1 | tr -dc 0-9)"
fact fuse "$([ -e /dev/fuse ] && echo yes || echo no)"
fact azure "$(curl -s -m 3 -H Metadata:true 'http://169.254.169.254/metadata/instance/compute?api-version=2021-02-01' | jq -r '[.location, .vmSize, .priority] | join(" ")' 2>/dev/null || echo unavailable)"
fact private_ip "$(hostname -I | awk '{print $1}')"
if command -v tailscale >/dev/null; then
  tailscale netcheck --format=json 2>/dev/null | jq -r '"FACT|nat_udp|\(.UDP)", "FACT|nat_mapping_varies_by_destination|\(.MappingVariesByDestIP)", "FACT|nat_ipv6|\(.IPv6)"'
fi
