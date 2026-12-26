# No lock file: install.packages() from a dated P3M snapshot, with rig's portable R.
# install.packages() runs make when Ncpus > 1, even for binary packages.
# shellcheck source=/dev/null
source /recipes/rig.sh
install_pkgs() {
  Rscript -e 'options(repos = "https://p3m.dev/cran/__linux__/manylinux_2_28/2026-12-23")
    install.packages(readLines(file.path("/sets", paste0(Sys.getenv("SET"), ".txt"))), 
      Ncpus = if (nzchar(Sys.which("make"))) parallel::detectCores() else 1)'
}
run_r() { Rscript "$@"; }
