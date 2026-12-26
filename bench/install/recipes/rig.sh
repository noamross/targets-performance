# rig + portable R + manylinux binaries, from a committed rproj.lock.
# Works on any glibc >= 2.28 Linux with curl and CA certificates.
export HOME=${HOME:-/root} PATH="$HOME/.local/bin:$PATH" RIG_MODE=user
RIG_VERSION=${RIG_VERSION:-0.12.1}
setup() {
  command -v curl >/dev/null || {
    apt-get update -qq && apt-get install -qq -y --no-install-recommends curl ca-certificates
  } >/dev/null 2>&1
  mkdir -p "$HOME/.local"
  curl -fsSL "https://github.com/r-lib/rig/releases/download/v$RIG_VERSION/rig-linux-$(uname -m)-$RIG_VERSION.tar.gz" |
    tar xz -C "$HOME/.local"
}
install_r() { rig add 4.6.2 --without-pak; }
install_pkgs() { cp "/sets/$SET/rproj.toml" "/sets/$SET/rproj.lock" . && rig proj sync --frozen --no-install-r; }
run_r() { .rvenv/bin/Rscript "$@"; }
