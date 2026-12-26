# pak::pkg_install() with rig's portable R and the portable P3M binaries.
# shellcheck source=/dev/null
source /recipes/rig.sh
install_pkgs() {
  Rscript -e 'install.packages("pak", quiet = TRUE)
    pak::pkg_install(readLines(file.path("/sets", paste0(Sys.getenv("SET"), ".txt"))))'
}
run_r() { Rscript "$@"; }
