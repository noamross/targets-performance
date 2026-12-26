#!/usr/bin/env bash
# Try a repository in one imitated cloud environment. Prints one JSON line.
# Usage: check.sh <environment> <repo> <setup command> <run command>
# Example: check.sh claude-r . "bash setup.sh" "Rscript -e 'targets::tar_make()'"
#
# Environments: environments.json next to this file. Ones without an "image" use this
# machine, so they only run on GitHub Actions. The others need docker, jq and perl.
# The files of <repo> are copied from its last commit. If it is a folder inside a repository, only
# that folder is copied. The copy is made by `git archive`, which leaves out .git, submodules, the
# content of LFS files and files marked export-ignore.
# In the two commands, any failing line counts, as in a GitHub workflow.
# Setup must leave its tools on the PATH: only files last from setup to run.
# Limits on disk and /tmp are sampled about once a second during the run: what is written and
# deleted again within that can go unseen.
# What the repository brings for a platform replaces the setup command: the SessionStart hooks of
# Claude and of Copilot's sandbox, and a Dockerfile for the platforms that run images. For
# copilot-actions the hooks are not used, the setup command is.
# On an arm64 machine everything is tested as arm64, but the cloud machines of Claude and Copilot
# are x86-64.
# EXTRA_DOMAINS="a.org b.org" allows more hosts. STRICT_GITHUB=1 blocks release downloads.
# Environments with "wasm" run the R script $WASM_SCRIPT instead of the two commands.
set -uo pipefail
here=$(cd "$(dirname "$0")" && pwd)
env=$1 setup=$3 run=$4
repo=$(cd "$2" && pwd) || exit 2
def=$(jq -ce --arg e "$env" '.[$e] // empty' "$here/environments.json") || {
  echo "Unknown environment '$env'. Known: $(jq -r 'keys_unsorted | join(" ")' "$here/environments.json")" >&2
  exit 2
}
field() { jq -r --arg k "$1" '.[$k] // empty' <<<"$def"; }
now() { perl -MTime::HiRes=time -e 'printf "%.1f", time'; }
since() { perl -e 'printf "%.1f", $ARGV[0] - $ARGV[1]' "$(now)" "$1"; }
log() { echo "--- $*" >&2; }
image=$(field image) agent=$(field agent) cpus=$(field cpus) mib=$(field memory_mib) dockerfile=''
id=rcheck-$env-$$ dir=/home/user/$(basename "$repo")
status=pass note='' background='' stopped='' hooked='' setup_s=null run_s=null background_s=null peak='' disk='' denied='[]'
work=$(mktemp -d)
trap 'rm -rf "$work"' EXIT

copy_repo() {
  if git -C "$repo" rev-parse HEAD >/dev/null 2>&1; then git -C "$repo" archive HEAD .
  else COPYFILE_DISABLE=1 tar c -C "$repo" .; fi
}
finish() {
  local s
  for s in $stopped; do note="${note:+$note; }a hook was stopped after $s s"; done
  [ -z "$note" ] || log "$note"
  if [ -n "$agent" ]; then
    # The host, and the reason if it is not the host itself. rcheck.invalid is the check's own probe.
    denied=$(docker logs "$id-proxy" 2>&1 | awk '/^DENY/ && $2 != "rcheck.invalid" {
      host = $2; $1 = $2 = ""; sub(/^ +/, ""); print ($0 == "host not in allowlist" ? host : host " (" $0 ")")
    }' | sort -u | jq -Rnc '[inputs]')
  fi
  jq -nc --arg environment "$env" --arg label "$(field label)" --arg status "$status" --arg note "$note" \
    --argjson setup_s "$setup_s" --argjson run_s "$run_s" --argjson background_s "$background_s" --argjson peak_mib "${peak:-null}" \
    --argjson disk_mb "${disk:-null}" --argjson denied "$denied" '$ARGS.named'
  exit 0
}
fail() { status=fail note=$1; finish; }
oom() {
  [[ $(docker exec "$1" cat /sys/fs/cgroup/memory.events 2>/dev/null) =~ oom_kill\ [1-9] ]] || return 0
  fail "out of memory at $mib MiB"
}

if [ -z "$image" ]; then
  [ "${GITHUB_ACTIONS:-}" = true ] || fail "needs a GitHub runner"
  : >"$work/env"; : >"$work/path"; mkdir "$work/repo"; cd "$work/repo" || exit 1
  copy_repo | tar x || fail "could not copy the repository"
  used() { df -m "$HOME" | awk 'NR == 2 {print $3}'; }
  used=$(used)
  t0=$(now)
  GITHUB_ENV=$work/env GITHUB_PATH=$work/path bash -eo pipefail -c "$setup" >&2 || fail "setup failed"
  setup_s=$(since "$t0")
  while IFS= read -r line || [ -n "$line" ]; do
    [[ ! $line =~ ^[A-Za-z_][A-Za-z_0-9]*'<<' ]] || fail "cannot read a value of several lines from GITHUB_ENV"
    export "${line?}"
  done <"$work/env"
  while read -r p || [ -n "$p" ]; do PATH=$p:$PATH; done <"$work/path"
  t0=$(now)
  bash -eo pipefail -c "$run" >&2 || { status=fail note="run failed"; }
  run_s=$(since "$t0")
  disk=$(($(used) - used))
  finish
fi

have=$(docker info --format '{{.NCPU}}') # docker refuses more CPUs than there are
limits=$(awk -v c="$cpus" -v h="$have" -v m="$mib" 'BEGIN {printf "--cpus %s --memory %dm --memory-swap %dm", (c < h ? c : h), m, m}')
wasm=$(field wasm)
if [ -n "$wasm" ]; then
  . "$here/wasm/run.sh"
  finish
fi

# shellcheck disable=SC2329 # the trap calls it
clean() { docker rm -f -v "$id" "$id-run" "$id-proxy"; docker network rm "$id"; docker rmi -f "$id-image"; }
trap 'clean >/dev/null 2>&1; rm -rf "$work"' EXIT
if [ "$image" = agent-vm ]; then
  packages=$(field packages)
  image=rcheck-agent-vm${packages:+-$env}
  docker build -q -t "$image" --build-arg PACKAGES="$packages" - <"$here/agent-vm.Dockerfile" >/dev/null ||
    fail "could not build the stand-in VM"
fi
in_vm() { docker exec -i -w "$dir" "$@"; }
if [ "$(field prebuilt)" = true ]; then
  { mkdir "$work/context" && copy_repo | tar x -C "$work/context"; } || fail "could not copy the repository"
fi

if [ -n "$agent" ]; then
  # The only way out is a proxy that refuses hosts the agent's network policy does not list.
  broken() { fail "the check itself failed: the proxy did not start ($1)"; }
  docker network create --internal "$id" >/dev/null || broken "no network"
  files=$(field domains | jq -r 'map("/check/" + .) | join(",")')
  docker create --name "$id-proxy" -e AGENT="$agent" -e ALLOW_FILES="$files" \
    -e EXTRA_DOMAINS="${EXTRA_DOMAINS:-}" -e STRICT_GITHUB="${STRICT_GITHUB:-0}" -e OWN_REPO="${GITHUB_REPOSITORY:-}" \
    mitmproxy/mitmproxy:12.3.2 mitmdump -q -s /check/allow.py --set connection_strategy=lazy --listen-port 8080 >/dev/null || broken "no container"
  docker cp -q "$here" "$id-proxy:/check" || broken "its rules could not be copied"
  docker start "$id-proxy" >/dev/null || broken "it did not start"
  docker network connect --alias proxy "$id" "$id-proxy" || broken "it did not join the network"
  ca=/home/mitmproxy/.mitmproxy/mitmproxy-ca-cert.pem
  for _ in $(seq 60); do docker exec "$id-proxy" test -s $ca && break; sleep 0.5; done
  docker exec "$id-proxy" test -s $ca || broken "no certificate"
  p=http://proxy:8080
  local_hosts=localhost,127.0.0.1
  proxied=(-e "HTTP_PROXY=$p" -e "HTTPS_PROXY=$p" -e "http_proxy=$p" -e "https_proxy=$p"
    -e "NO_PROXY=$local_hosts" -e "no_proxy=$local_hosts")
  # Node, and tools with certificates of their own, do not read the system's.
  [ "$agent" != claude ] || proxied+=(-e NODE_EXTRA_CA_CERTS=/usr/local/share/ca-certificates/proxy.crt
    -e SSL_CERT_FILE=/etc/ssl/certs/ca-certificates.crt)
  # shellcheck disable=SC2086
  docker run -d --name "$id" $limits --network "$id" "$image" sleep 3600 >/dev/null || fail "could not start $image"
  docker exec "$id-proxy" cat $ca | docker exec -i "$id" sh -c \
    'cat > /usr/local/share/ca-certificates/proxy.crt; update-ca-certificates' >/dev/null 2>&1 ||
    broken "its certificate could not be installed"
  # A proxy that runs without its rules would let everything through.
  code=''
  for _ in $(seq 20); do
    code=$(docker exec "$id" curl -s -m 5 -o /dev/null -w '%{http_code}' -x $p http://rcheck.invalid/)
    [ "$code" != 403 ] || break
    sleep 0.5
  done
  [ "$code" = 403 ] || broken "it does not refuse hosts"
elif [ -f "$work/context/Dockerfile" ]; then
  log "docker build for $env"
  t0=$(now)
  docker build -t "$id-image" "$work/context" >&2 || { setup_s=$(since "$t0"); fail "docker build failed"; }
  setup_s=$(since "$t0")
  dir=$(docker image inspect -f '{{.Config.WorkingDir}}' "$id-image")
  dir=${dir:-/}
  dockerfile=true
else
  now_limits=$limits
  [ "$(field prebuilt)" != true ] || now_limits='' # images are built elsewhere, without the limits
  # shellcheck disable=SC2086
  docker run -d --name "$id" $now_limits "$image" sleep 3600 >/dev/null || fail "could not start $image"
  docker exec "$id" sh -c 'command -v bash && command -v curl' >/dev/null ||
    docker exec "$id" sh -c 'if command -v apt-get; then apt-get update && apt-get install -y --no-install-recommends bash curl ca-certificates
      else apk add bash curl ca-certificates; fi' >/dev/null 2>&1 || fail "could not install curl"
fi
# Copy the repository into the container and set it up there.
prepare() {
  docker exec "$id" mkdir -p "$dir" || fail "could not copy the repository"
  copy_repo | docker exec -i "$id" tar x -C "$dir" 2>/dev/null || fail "could not copy the repository"

  log "setup in $env"
  hook='' vars=() nl=$'\n'
  # A script that runs each hook by itself, as the agents do. At its time limit (.t) a hook is
  # killed, and the agent goes on.
  # shellcheck disable=SC2016
  each='.[] | if .t == null then "bash -c \(.c | @sh) || exit 1"
else "s=$SECONDS e=0; timeout -s KILL \(.t) bash -c \(.c | @sh) || e=$?
if [ $e = 137 ] && [ $((SECONDS - s)) -ge \(.t | floor) ]; then echo \(.t) >>/tmp/rcheck_stopped; elif [ $e != 0 ]; then exit 1; fi" end'
  if [ "$(field setup_network)" = open ]; then
    # Copilot runs copilot-setup-steps.yml before its firewall starts.
    docker network connect bridge "$id"
  else
    case $agent in
      claude)
        f=.claude/settings.json
        # hooks <which>. Claude does not enforce the limit on async hooks, but does on asyncRewake ones.
        hooks() {
          docker exec -w "$dir" "$id" sh -c "[ ! -e $f ] || cat $f" |
            jq -r "[.hooks.SessionStart[]? | select((.matcher // \"\") as \$m
              | \$m == \"\" or \$m == \"*\" or (\"startup\" | test(\"^(\(\$m))\$\"))) | .hooks[]?
              | select(($1) and .command)
              | {c: .command, t: (if .async == true and .asyncRewake != true then null else .timeout // 600 end)}] | $each"
        }
        hook=$(hooks '.async != true and .asyncRewake != true') || fail "cannot read the hooks in $f"
        background=$(hooks '.async == true or .asyncRewake == true') || fail "cannot read the hooks in $f"
        vars=("${proxied[@]}" -e CLAUDE_CODE_REMOTE=true -e CLAUDE_PROJECT_DIR="$dir" -e CLAUDE_ENV_FILE=/tmp/claude_env) ;;
      copilot)
        while IFS= read -r f; do
          [ -n "$f" ] || continue
          more=$(docker exec -w "$dir" "$id" cat "$f" | jq -r "[.hooks.sessionStart[]?
            | {c: (.bash // .command), t: (.timeoutSec // .timeout // 30)} | select(.c)] | $each") ||
            fail "cannot read the hooks in $f"
          hook+=${more:+$more$nl}
        done <<<"$(docker exec -w "$dir" "$id" sh -c 'for f in .github/hooks/*.json; do [ ! -e "$f" ] || echo "$f"; done')"
        vars=("${proxied[@]}" -e COPILOT_AGENT_PROMPT=check) ;;
    esac
  fi
  t0=$(now)
  if [ -n "$background" ]; then
    # Claude starts hooks marked "async" together with the others and does not wait for them.
    { in_vm "${vars[@]+"${vars[@]}"}" "$id" bash -eo pipefail -c "$background" >&2; echo $? >"$work/background"; since "$t0" >"$work/background_s"; } &
    background_pid=$!
  fi
  if [ -n "$hook$background" ]; then hooked=true; else hook=$setup; fi
  ok=true
  [ -z "$hook" ] || in_vm "${vars[@]+"${vars[@]}"}" "$id" bash -eo pipefail -c "$hook" >&2 || ok=false
  setup_s=$(since "$t0")
  stopped=$(docker exec "$id" cat /tmp/rcheck_stopped 2>/dev/null)
  [ $ok = true ] || { oom "$id"; fail "setup failed"; }
  [ "$(field setup_network)" != open ] || docker network disconnect bridge "$id"
  disk=$(docker exec "$id" du -xsm / 2>/dev/null | cut -f1)
}
[ -n "$dockerfile" ] || prepare

target=$id vars=()
[ -z "$agent" ] || vars=("${proxied[@]}")
if [ "$(field prebuilt)" = true ]; then
  # Start what setup or the Dockerfile made as a fresh container with the platform's limits.
  target=$id-run
  if [ -n "$dockerfile" ]; then
    disk=$(docker run --rm --entrypoint du "$id-image" -xsm / 2>/dev/null | cut -f1)
  else
    docker commit "$id" "$id-image" >/dev/null
    docker rm -f "$id" >/dev/null
  fi
  only=()
  # As on AWS Lambda: an ordinary user, who may write only to /tmp, which starts empty
  [ "$(field read_only)" != true ] || only=(--read-only --ipc none --user 993:990
    --mount 'type=volume,dst=/tmp,volume-nocopy' -e HOME=/tmp)
  # shellcheck disable=SC2086
  docker run -d --name "$target" $limits "${only[@]+"${only[@]}"}" --entrypoint sleep "$id-image" 3600 >/dev/null ||
    fail "could not start the image"
  # Only /tmp is writable on a read-only platform, so the project runs from a copy there.
  if [ "$(field read_only)" = true ]; then
    docker exec -u 0 "$target" chmod 1777 /tmp
    if [ "$dir" != / ]; then
      docker exec "$target" cp -R "$dir" /tmp/work >&2 || fail "an ordinary user cannot read $dir"
      dir=/tmp/work
    fi
  fi
fi
tmp_limit=$(field tmp_mb)
# What /tmp holds in MB, where it is limited, and the bytes in the container's own layer
measure() {
  local tmp=0
  [ -z "$tmp_limit" ] || tmp=$(docker exec -u 0 "$target" du -sm /tmp 2>/dev/null | cut -f1)
  echo "${tmp:-0} $(docker inspect --size -f '{{.SizeRw}}' "$target")"
}
read -r tmp_before layer_before <<<"$(measure)"
while kill -0 $$ 2>/dev/null; do measure; sleep 1; done >"$work/samples" 2>/dev/null &
sampler=$!

disk_setup=$disk
log "run in $env"
t0=$(now)
in_vm "${vars[@]+"${vars[@]}"}" "$target" bash -eo pipefail -c "[ ! -s /tmp/claude_env ] || . /tmp/claude_env
$run" >&2 ||
  { status=fail note="run failed"; }
run_s=$(since "$t0")
if [ -n "$background" ]; then
  wait "$background_pid"
  stopped_now=$(docker exec "$id" cat /tmp/rcheck_stopped 2>/dev/null)
  stopped=${stopped_now:-$stopped}
  background_s=$(cat "$work/background_s")
  [ "$(cat "$work/background")" = 0 ] || { status=fail; note="${note:+$note; }background hook failed"; }
fi
kill $sampler
wait $sampler 2>/dev/null
measure >>"$work/samples"
# The most that the samples saw
read -r tmp layer <<<"$(awk '$1 > t {t = $1} $2 > l {l = $2} END {printf "%d %.0f", t, l}' "$work/samples")"
peak=$(docker exec "$target" cat /sys/fs/cgroup/memory.peak 2>/dev/null | awk '{printf "%.0f", $1 / 1048576}')
oom "$target"
after=$(docker exec -u 0 "$target" du -xsm / 2>/dev/null | cut -f1)
[ "${after:-0}" -le "${disk:-0}" ] || disk=$after
grown=$((${disk_setup:-0} + (layer - layer_before) / 1048576))
[ "$grown" -le "${disk:-0}" ] || disk=$grown
if [ -n "$tmp_limit" ]; then
  # What the run added: the copy of the project is the check's own.
  tmp=$((tmp - tmp_before))
  [ "$tmp" -le "$tmp_limit" ] || fail "/tmp holds $tmp MB, the limit is $tmp_limit MB"
fi
limit=$(field disk_mb)
if [ -n "$limit" ] && [ "${disk:-0}" -gt "$limit" ]; then status=fail note="needs $disk MB of disk, the limit is $limit MB"; fi
limit=$(field setup_limit_s)
# Claude caches what its setup script made only if that was quick. Hooks run in every session.
if [ -z "$hooked" ] && [ -n "$limit" ] && perl -e 'exit !($ARGV[0] > $ARGV[1])' "$setup_s" "$limit"; then
  note="${note:+$note; }setup takes longer than $limit s, so it is not cached"
fi
finish
