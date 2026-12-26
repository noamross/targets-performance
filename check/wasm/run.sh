# shellcheck shell=bash disable=SC2154,SC2034
# Sourced by check.sh for the environments that run R as WebAssembly in a JavaScript runtime.
# They have no shell, so $WASM_SCRIPT names the R script of the repository to run. Its packages come
# from webR's repository (see packages.mjs). Setup is what a deploy does: npm, and for the platforms
# that forbid downloading or compiling Wasm the bundle. Run starts R and ends with the script.
script=${WASM_SCRIPT:-} server=''
# Two free ports
read -r port inspector <<<"$(node -e 'const net = require("net"), s = [1, 2].map(() => net.createServer());
  let n = 0; s.forEach((a) => a.listen(0, () => { if (++n < s.length) return;
    console.log(s.map((b) => b.address().port).join(" ")); s.forEach((b) => b.close()); }));')"
trap '[ -z "$server" ] || { pkill -P "$server"; kill "$server"; } 2>/dev/null; docker rm -f "$id" >/dev/null 2>&1; rm -rf "$work"' EXIT
[ -n "$script" ] || fail "WebAssembly has no shell to run '$run': set wasm-script to an R script"
{ mkdir "$work/repo" "$work/wasm" "$work/out" && copy_repo | tar x -C "$work/repo"; } || fail "could not copy the repository"
[ -f "$work/repo/$script" ] || fail "the repository has no $script"
tar c -C "$here/wasm" --exclude node_modules --exclude generated --exclude .cache . | tar x -C "$work/wasm"
cd "$work/wasm" || exit 1

[ "$wasm" = workerd ] || docker pull -q "$image" >/dev/null || fail "could not get $image" # not timed: the platform has it
log "setup in $env"
t0=$(now)
only=(--omit=dev) && [ "$wasm" != workerd ] || only=()
npm ci --no-audit --no-fund "${only[@]+"${only[@]}"}" >&2 || fail "npm ci failed"
if [ "$wasm" != npm ]; then
  # In the background, so that an interrupted check can stop it
  node build.mjs --repo "$work/repo" --script "$script" >"$work/built" &
  server=$!
  wait "$server"
  server=''
  built=$(tail -1 "$work/built")
  disk=$(jq -re '.bundle_mib | tonumber | round' <<<"${built:-null}") || fail "could not build the bundle"
  code="setwd('/repo'); source('$script')"
fi
setup_s=$(since "$t0")

log "run in $env"
case $wasm in
  npm)
    t0=$(now)
    # shellcheck disable=SC2046,SC2086,SC2016
    docker run --name "$id" $limits -v "$work:/work:ro" -v "$work/out:/out" -w /tmp -e WASM_PACKAGES --entrypoint "" "$image" sh -c '
      cp -R /work/repo /tmp/repo
      "$@" /work/wasm/npm.mjs /tmp/repo "$0"; status=$?
      cat /sys/fs/cgroup/memory.peak >/out/peak
      exit $status' "$script" $(field command) >&2
    exit_code=$?
    run_s=$(since "$t0")
    peak=$(awk '{printf "%.0f", $1 / 1048576}' "$work/out/peak" 2>/dev/null)
    if [ "$(docker inspect -f '{{.State.OOMKilled}}' "$id")" = true ]; then fail "out of memory at $mib MiB"; fi
    [ $exit_code = 0 ] || fail "run failed"
    ;;
  workerd)
    npx wrangler dev --local --port "$port" --inspector-port "$inspector" \
      --show-interactive-dev-session=false >"$work/dev.log" 2>&1 &
    server=$!
    for _ in $(seq 150); do grep -q 'Ready on' "$work/dev.log" && break; sleep 0.2; done
    t0=$(now)
    answer=$(curl -sS --fail-with-body -m 120 "localhost:$port/" --data-binary "$code" 2>&1) || answer="ERROR: $answer"
    run_s=$(since "$t0")
    echo "$answer" >&2
    # Local workerd has no memory limit, so compare what R and JavaScript hold with the platform's.
    peak=$(curl -sS --fail -m 5 "localhost:$port/memory" | jq -er '.r_memory_bytes / 1048576') && js=$(node heap.mjs "$inspector") &&
      peak=$(awk -v r="$peak" -v js="$js" 'BEGIN {printf "%.0f", r + js}') || peak=''
    limit=$(field bundle_mib)
    [ "$disk" -le "$limit" ] || fail "the bundle has $disk MiB, the limit is $limit MiB"
    [[ $answer != ERROR:* ]] || fail "run failed: ${answer:0:160}"
    [ -n "$peak" ] || fail "could not measure its memory"
    [ "$peak" -le "$mib" ] || fail "needs $peak MiB of memory, the limit is $mib MiB"
    ;;
  supabase)
    docker run -d --name "$id" -v "$work/wasm:/wasm:ro" -p "$port:9000" "$image" \
      start --main-service /wasm/supabase/main -p 9000 >/dev/null
    sleep 3
    t0=$(now)
    reply=$(curl -sS -m 120 "localhost:$port/" --data-binary "$code" 2>&1)
    run_s=$(since "$t0")
    answer=$(jq -er .answer <<<"$reply" 2>/dev/null) || answer="ERROR: $reply"
    echo "$answer" >&2
    [[ $answer != ERROR:* ]] || fail "run failed: ${answer:0:160}"
    ;;
esac
