# conda-forge through pixi. Reaches only github.com and conda.anaconda.org.
setup() {
  command -v curl >/dev/null || {
    apt-get update -qq && apt-get install -qq -y --no-install-recommends curl ca-certificates
  } >/dev/null 2>&1
  curl -fsSL "https://github.com/prefix-dev/pixi/releases/download/v0.87.0/pixi-$(uname -m)-unknown-linux-musl.tar.gz" |
    tar xz -C /usr/local/bin
}
install_r() { pixi init -q . && pixi add -q "r-base 4.5.*"; }
install_pkgs() {
  local pkgs
  pkgs=$(tr '[:upper:]' '[:lower:]' < "/sets/$SET.txt" | sed 's/^/r-/')
  # shellcheck disable=SC2086
  pixi add -q $pkgs
}
run_r() { pixi run -q Rscript "$@"; }
