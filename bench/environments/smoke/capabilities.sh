#!/bin/bash
# Run every capability probe, each in its own R process, 4 at a time.
# Usage: capabilities.sh <Rscript command...>
set -uo pipefail
here=$(cd "$(dirname "$0")" && pwd)
export here
probes=$("$@" "$here/capabilities.R") && [ -n "$probes" ] || { echo "Could not list the probes with: $*" >&2; exit 1; }
xargs -P "${JOBS:-4}" -I{} bash -c '
  name=$1; shift
  out=$(timeout 90 "$@" "$here/capabilities.R" "$name" 2>/dev/null | grep "^CAP|")
  echo "${out:-CAP|$name|crash|NA|no result (killed, timed out or segfault)}"' _ {} "$@" <<<"$probes" | sort
