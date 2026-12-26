# Posit's standalone R tarball, without rig, plus install.packages() from a dated P3M snapshot.
# https://github.com/rstudio/r-builds
setup() {
  command -v curl >/dev/null || {
    apt-get update -qq && apt-get install -qq -y --no-install-recommends curl ca-certificates
  } >/dev/null 2>&1
}
install_r() {
  local suffix=
  [ "$(uname -m)" = x86_64 ] || suffix=-arm64
  mkdir -p "$WORK/R"
  curl -fsSL "https://cdn.posit.co/r/manylinux_2_28/R-4.6.2-manylinux_2_28$suffix.tar.gz" |
    tar xz -C "$WORK/R" --strip-components=1
}
# install.packages() runs make when Ncpus > 1, even for binary packages.
install_pkgs() {
  run_r -e 'install.packages(readLines(file.path("/sets", paste0(Sys.getenv("SET"), ".txt"))),
    repos = "https://p3m.dev/cran/__linux__/manylinux_2_28/2026-12-23",
    Ncpus = if (nzchar(Sys.which("make"))) parallel::detectCores() else 1)'
}
run_r() { "$(find "$WORK/R" -path '*/lib/R/bin/Rscript' | head -1)" "$@"; }
