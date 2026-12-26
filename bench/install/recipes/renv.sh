# renv::restore() from renv.lock, with rig's portable R and the portable P3M binaries.
# shellcheck source=/dev/null
source /recipes/rig.sh
install_pkgs() {
  cp "/sets/$SET/renv.lock" . &&
    export RENV_CONFIG_REPOS_OVERRIDE=https://p3m.dev/cran/__linux__/manylinux_2_28/latest &&
    Rscript -e 'install.packages("renv", quiet = TRUE); dir.create("library"); renv::restore(library = "library", prompt = FALSE)'
}
run_r() { R_LIBS="$WORK/library" Rscript "$@"; }
