#!/usr/bin/env bash
# Run by action.yml. Installs rig, then R and the packages of the project in $DIR, and puts R on PATH.
# shellcheck disable=SC2016 # the dollar signs belong to R
set -euo pipefail

# GitHub shows the checksum of every file beside it on the release page.
version=0.12.1
checksums="
690c8554dbc41c64f7eb9690df9a7cc9280f6e074327e2832ad3961ff18a2c5d  rig-linux-x86_64-$version.tar.gz
260ebc81d6c34efa43e94d28eed5f430eae04ac654b20799bc29506fece59cf1  rig-linux-aarch64-$version.tar.gz
94e0767f7c2d27fa87ce9c8eb93764fea748616890e6fd42d9c279cfe54610bc  rig-macos-x86_64-$version.tar.gz
63b697664cc5318d95a3c984a6cb250bbfaaaddbc6df7cc0e50c277e1b5c9c35  rig-macos-arm64-$version.tar.gz
e0645f3d871944c50806fe750524b5ed984b6d83292f5970f1d9f48a58a2cedc  rig-windows-x86_64-$version.zip
9ce6260669f485d07311a45d515c0677ff9672aa475a7f9450aba350a73c5eef  rig-windows-arm64-$version.zip"

case $RUNNER_OS-$RUNNER_ARCH in
Linux-X64) file=rig-linux-x86_64-$version.tar.gz ;;
Linux-ARM64) file=rig-linux-aarch64-$version.tar.gz ;;
macOS-X64) file=rig-macos-x86_64-$version.tar.gz ;;
macOS-ARM64) file=rig-macos-arm64-$version.tar.gz ;;
Windows-X64) file=rig-windows-x86_64-$version.zip ;;
Windows-ARM64) file=rig-windows-arm64-$version.zip ;;
*) echo "::error::setup-r has no rig for $RUNNER_OS on $RUNNER_ARCH" && exit 1 ;;
esac

on_path() { # for this script and for the steps that follow
  if [ "$RUNNER_OS" = Windows ]; then PATH=$(cygpath -u "$1"):$PATH; else PATH=$1:$PATH; fi
  if [ "$RUNNER_OS" = Windows ]; then cygpath -w "$1"; else echo "$1"; fi >>"$GITHUB_PATH"
}

tools=$HOME/.local
archive=$RUNNER_TEMP/$file
mkdir -p "$tools"
curl -fsSL --retry 3 "https://github.com/r-lib/rig/releases/download/v$version/$file" -o "$archive"
(cd "$RUNNER_TEMP" && grep "  $file\$" <<<"$checksums" | sha256sum -c -)
case $file in
*.zip) "$(cygpath -u "$SYSTEMROOT")/System32/tar.exe" xf "$(cygpath -w "$archive")" -C "$(cygpath -w "$tools")" bin ;;
*) tar xzf "$archive" -C "$tools" bin/rig ;;
esac
on_path "$tools/bin"
rig config set mode=user # R goes into the home folder and needs no administrator

cd "$DIR"
locked=''
if [ -f rproj.lock ] || [ -f renv.lock ]; then
  if [ -z "$R_VERSION" ]; then
    locked=yes
  elif [ ! -f DESCRIPTION ]; then
    echo "::error::r-version takes the packages from DESCRIPTION, and $DIR has none. Leave r-version empty to use the lock file." && exit 1
  fi
elif [ ! -f DESCRIPTION ]; then
  if [ -f rproj.toml ]; then
    echo "::error::$DIR has rproj.toml and no rproj.lock. Run 'rig proj lock' there and commit rproj.lock." && exit 1
  fi
  echo "::notice::No rproj.lock, renv.lock or DESCRIPTION in $DIR: only R (and packages) is installed."
fi
if [ -n "$locked" ]; then
  if [ ! -f rproj.lock ]; then
    project=$(mktemp -d "$RUNNER_TEMP/r-project.XXXXXX") # one for each call
    cp renv.lock "$project/"
    cd "$project"
    rig -q proj renv import
    echo RENV_CONFIG_AUTOLOADER_ENABLED=FALSE >>"$GITHUB_ENV"
  fi
  rig -q proj sync --frozen
  config() { sed -n "s/^$1 = //p" .rvenv/rvenv.cfg | tr -d '\r' | sed 's|\\|/|g'; }
  on_path "$(dirname "$(config r-binary)")"
  options=(-l tools -r "$(config r-version)") # rig adds the library of this name to every project
  [ -z "$PACKAGES" ] || rig -q library add tools -r "$(config r-version)" || true # it may exist
  # So that R finds the packages from any folder.
  Rscript --vanilla -e 'cat("R_LIBS_USER=", paste(commandArgs(TRUE), collapse = .Platform$path.sep), "\n", sep = "")' \
    "$PWD/.rvenv/lib" "$(config tools-lib)" >>"$GITHUB_ENV"
  echo SETUP_R_LOCKED=yes >>"$GITHUB_ENV"
else
  # renv's .Rprofile would hide the packages that are installed here.
  if [ -f renv.lock ]; then
    export RENV_CONFIG_AUTOLOADER_ENABLED=FALSE
    echo RENV_CONFIG_AUTOLOADER_ENABLED=FALSE >>"$GITHUB_ENV"
  fi
  previous=${SETUP_R_LOCKED:-}
  [ -z "$previous" ] || unset R_LIBS_USER # it names the library of an earlier call with a lock file
  name=$(rig -q add "${R_VERSION:-release}" --without-pak --json | jq -r .name) # 4.5.3 for 4.5
  rig -q default "$name"
  # GITHUB_ENV cannot unset a variable, so later steps get R's own user library by name.
  [ -z "$previous" ] ||
    Rscript --vanilla -e 'cat("R_LIBS_USER=", Sys.getenv("R_LIBS_USER"), "\n", sep = "")' >>"$GITHUB_ENV"
  options=(-r "$name")
  if [ -f DESCRIPTION ]; then
    PACKAGES=". $PACKAGES"
    options+=(--no-install-self --dev --ignore-unavailable)
    [ "$RUNNER_OS" != Windows ] || [ ! -d src ] || rig -q add rtools
  fi
fi

universe=''
if [ "$RUNNER_OS" = Linux ]; then
  if [ "${name:-}" = devel ]; then
    # Package Manager has no binaries for R-devel. R-universe has, for one release of Ubuntu.
    curl -fsSL --retry 3 https://cran.r-universe.dev/api/sysdeps -o "$RUNNER_TEMP/sysdeps.json"
    # shellcheck source=/dev/null
    codename=$(. /etc/os-release && echo "${VERSION_CODENAME:-}")
    [ "$(jq -r '.[0].distro' "$RUNNER_TEMP/sysdeps.json")" != "$codename" ] || universe=$codename-$(uname -m)
  fi
  if [ -n "$universe" ]; then
    minor=$(Rscript --vanilla -e 'cat(R.version$major, sub("[.].*", "", R.version$minor), sep = ".")')
    rig -q repos add universe "https://cran.r-universe.dev/bin/linux/$universe/$minor" --type cran-like --force
    options+=(--without-repos --with-repos=universe)
  elif [ "${name:-}" != devel ]; then
    options+=(--platform "$(uname -m)-unknown-linux-gnu") # portable binaries, which need no system packages
  fi
fi
if [ -n "$PACKAGES" ]; then
  read -ra packages <<<"${PACKAGES//$'\n'/ }"
  rig -q pkg install "${options[@]}" "${packages[@]}"
fi
if [ -n "$universe" ]; then
  # These binaries use Ubuntu's own libraries, and rig does not know which.
  missing=$(Rscript --vanilla -e '
    files <- list.files(.libPaths()[1], "[.]so$", recursive = TRUE, full.names = TRUE)
    incomplete <- \(file) any(grepl("not found", system2("ldd", file, stdout = TRUE)))
    cat(basename(dirname(dirname(Filter(incomplete, files)))))')
  system=$(jq -r --arg missing "$missing" '($missing | split(" ")) as $missing
    | [.[] | select(any(.usedby[]; .package | IN($missing[]))) | .packages[]] | unique | join(" ")' "$RUNNER_TEMP/sysdeps.json")
  if [ -n "$system" ]; then
    read -ra system <<<"$system"
    sudo apt-get update -qq
    sudo apt-get install -qq -y --no-install-recommends "${system[@]}"
  fi
fi

echo "r-version=$(Rscript --vanilla -e 'cat(as.character(getRversion()))')" | tee -a "$GITHUB_OUTPUT"
