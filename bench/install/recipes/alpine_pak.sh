# Alpine with everything compiled by pak, which also installs apk system
# libraries. pak prints a build time per package.
setup() {
  apk add --no-cache gcc g++ gfortran musl-dev make cmake linux-headers bash curl zip coreutils findutils
  Rscript -e 'install.packages("pak", repos = sprintf("https://r-lib.github.io/p/pak/stable/%s/%s/%s",
    .Platform$pkgType, R.Version()$os, R.Version()$arch))'
}
install_r() { :; }
install_pkgs() {
  export MAKEFLAGS="-j$(nproc)" ARROW_USE_PKG_CONFIG=false
  apk add --no-cache apache-arrow-dev || true
  mkdir -p ~/.R && echo "LDFLAGS+=-fPIC" >> ~/.R/Makevars
  Rscript -e 'options(pkg.sysreqs = TRUE); pak::pkg_install(readLines(file.path("/sets", paste0(Sys.getenv("SET"), ".txt"))))'
}
run_r() { Rscript "$@"; }
