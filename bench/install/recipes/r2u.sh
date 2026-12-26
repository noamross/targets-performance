# rocker/r2u: CRAN as Ubuntu .deb files, system libraries resolved by apt.
setup() { apt-get update -qq; }
install_r() { :; }
install_pkgs() {
  local pkgs
  pkgs=$(tr '[:upper:]' '[:lower:]' < "/sets/$SET.txt" | sed 's/^/r-cran-/')
  # shellcheck disable=SC2086
  DEBIAN_FRONTEND=noninteractive apt-get install -qq -y --no-install-recommends $pkgs
}
run_r() { Rscript "$@"; }
