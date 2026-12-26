#!/bin/sh
# R on FreeBSD: what works without root, as on shared hosting?
# Runs as root in a throwaway FreeBSD VM; each test is independent and prints
# one RESULT line. Usage: sh bench/environments/freebsd.sh
export ASSUME_ALWAYS_YES=yes
say() { echo "RESULT|$1|$2"; }
secs() { date +%s; }
work=$(mktemp -d); chmod 755 "$work"
abi=$(pkg config abi)
say host "$(uname -r) $(uname -m) abi=$abi cpus=$(sysctl -n hw.ncpu)"

t=$(secs)
pkg update -q && pkg install -q R curl jq >/dev/null 2>&1
say install_base_R "$(R --version | head -1) in $(( $(secs) - t ))s"
pw useradd -n member -m -s /bin/sh
as_member() { su -l member -c "$1"; }
rminor=$(Rscript -e 'cat(as.character(getRversion()[1, 1:2]))')

# 1. Linux manylinux binaries in native FreeBSD R
as_member "mkdir -p many && cd many &&
  v=\$(curl -fsSL https://p3m.dev/cran/latest/src/contrib/PACKAGES | awk '/^Package: jsonlite\$/ {f=1} f && /^Version:/ {print \$2; exit}') &&
  curl -fsSL -A 'R/$rminor.1 R ($rminor.1 x86_64-pc-linux-gnu x86_64 linux-gnu)' -o j.tgz \
    https://p3m.dev/cran/latest/bin/linux/manylinux_2_28-x86_64/$rminor/src/contrib/jsonlite_\$v.tar.gz &&
  tar xzf j.tgz && file jsonlite/libs/jsonlite.so" 2>&1 | tail -1
out=$(as_member "Rscript -e '.libPaths(\"~/many\"); library(jsonlite); cat(toJSON(1:3))'" 2>&1 | tail -3 | tr '\n' ' ')
say manylinux_in_native_R "$out"

# 2. FreeBSD's own binary packages, unpacked in a home directory without root
t=$(secs)
as_member "mkdir -p fetch rlib && cd fetch &&
  curl -fsSL https://pkg.freebsd.org/$abi/latest/packagesite.pkg | tar -xOf - packagesite.yaml > site.jsonl &&
  todo='R-cran-dplyr R-cran-jsonlite R-cran-readr R-cran-httr2'; seen=''
  while [ -n \"\$todo\" ]; do
    set -- \$todo; p=\$1; shift; todo=\$*
    case \" \$seen \" in *\" \$p \"*) continue ;; esac; seen=\"\$seen \$p\"
    row=\$(jq -c --arg p \"\$p\" 'select(.name == \$p)' site.jsonl | head -1)
    path=\$(echo \"\$row\" | jq -r .repopath)
    curl -fsSL \"https://pkg.freebsd.org/$abi/latest/\$path\" | tar -xf - -C ~/fetch 2>/dev/null
    todo=\"\$todo \$(echo \"\$row\" | jq -r '.deps // {} | keys[] | select(startswith(\"R-cran-\"))' | tr '\n' ' ')\"
  done
  cp -R usr/local/lib/R/library/* ~/rlib/; ls ~/rlib | wc -l"
out=$(as_member "Rscript -e '.libPaths(\"~/rlib\"); library(dplyr); library(readr); library(httr2); library(jsonlite); cat(\"loaded\", nrow(count(mtcars, cyl)), resp_status(req_perform(request(\"https://p3m.dev/__api__/status\"))))'" 2>&1 | tail -2 | tr '\n' ' ')
say freebsd_pkgs_without_root "$out in $(( $(secs) - t ))s"

# 3. Compile from source as a member, with a per-process CPU limit
t=$(secs)
as_member "mkdir -p src && ulimit -t 300 &&
  /usr/bin/time -l Rscript -e 'install.packages(c(\"dplyr\",\"readr\",\"httr2\",\"jsonlite\"), lib = \"~/src\", repos = \"https://cloud.r-project.org\", Ncpus = 1)' > src.log 2>&1; tail -20 src.log | grep -E 'real|maximum resident'; grep -E 'ERROR|CPU' src.log | head -5"
out=$(as_member "Rscript -e '.libPaths(\"~/src\"); for (p in c(\"dplyr\",\"readr\",\"httr2\",\"jsonlite\")) cat(p, requireNamespace(p, quietly = TRUE, lib.loc = \"~/src\"), \"\")'" 2>&1 | tail -1)
say compile_from_source_cpu300 "$out in $(( $(secs) - t ))s wall, 1 job"

# 4. webR under FreeBSD's Node
t=$(secs)
pkg install -q node24 npm-node24 >/dev/null 2>&1
if [ -f bench/wasm/webr/run.mjs ]; then
  cp -R bench/wasm/webr "$work/webr" && chown -R member "$work/webr"
  as_member "cd $work/webr && npm install --silent --no-audit --no-fund webr@0.6.1 >/dev/null 2>&1; node run.mjs small" 2>&1 | tail -3 > "$work/webr.out"
  say webr_on_node "$(tr '\n' ' ' < "$work/webr.out") in $(( $(secs) - t ))s"
fi

# 5. Linux R through the Linuxulator (needs root and a kernel module)
t=$(secs)
(sysrc linux_enable=YES && service linux start && pkg install -q linux_base-rl9) >/dev/null 2>&1
say linux_module "$(kldstat | grep -c linux) modules loaded"
curl -fsSL -o "$work/rig.tgz" https://github.com/r-lib/rig/releases/download/v0.12.1/rig-linux-x86_64-0.12.1.tar.gz &&
  mkdir -p "$work/rig" && tar xzf "$work/rig.tgz" -C "$work/rig" && brandelf -t Linux "$work/rig/bin/rig" 2>/dev/null
out=$(HOME=/root RIG_MODE=user "$work/rig/bin/rig" add 4.6.2 --without-pak 2>&1 | tail -2 | tr '\n' ' ')
say linuxulator_rig "$out"
out=$(HOME=/root RIG_MODE=user "$work/rig/bin/rig" run --help >/dev/null 2>&1; r=$(find /root/.local/share/rig -path '*bin/Rscript' 2>/dev/null | head -1); [ -n "$r" ] && /compat/linux/bin/bash "$r" -e 'cat(R.version$platform)' 2>&1 | tail -1)
say linuxulator_R "$out in $(( $(secs) - t ))s"
exit 0
