# rhub/r-minimal (Alpine, musl): no package binaries, so everything compiles.
setup() { :; }
install_r() { :; }
install_pkgs() {
  case $SET in
    small)
      installr -d -t "curl-dev openssl-dev linux-headers" -a "libcurl libssl3" \
        dplyr readr httr2 jsonlite ;;
    *) echo "no r-minimal recipe for set $SET" >&2; return 1 ;;
  esac
}
run_r() { Rscript "$@"; }
