# rv sync, with rig's portable R and the portable P3M binaries.
# shellcheck source=/dev/null
source /recipes/rig.sh
install_pkgs() {
  curl -fsSL "https://github.com/A2-ai/rv/releases/download/v0.24.0/rv-v0.24.0-$(uname -m)-unknown-linux-gnu.tar.gz" |
    tar xz -C "$HOME/.local/bin" || return 1
  {
    printf '[project]\nname = "bench"\nr_version = "4.6"\n'
    printf 'repositories = [{alias = "P3M", url = "https://p3m.dev/cran/__linux__/manylinux_2_28/2026-12-23"}]\n'
    printf 'dependencies = [%s]\n' "$(sed 's/.*/"&"/' "/sets/$SET.txt" | paste -sd, -)"
  } > rproject.toml
  rv sync
}
run_r() { R_LIBS="$(realpath "$(rv library)")" Rscript "$@"; } # absolute, or worker processes lose it
