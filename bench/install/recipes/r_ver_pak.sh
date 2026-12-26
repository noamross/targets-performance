# rocker/r-ver + pak + P3M noble binaries + apt system libraries.
# The usual container route, without a prebaked apt layer or caches.
setup() {
  Rscript -e 'install.packages("pak", repos = sprintf("https://r-lib.github.io/p/pak/stable/%s/%s/%s",
    .Platform$pkgType, R.Version()$os, R.Version()$arch))'
}
install_r() { :; }
install_pkgs() { Rscript -e 'pak::pkg_install(readLines(file.path("/sets", paste0(Sys.getenv("SET"), ".txt"))))'; }
run_r() { Rscript "$@"; }
