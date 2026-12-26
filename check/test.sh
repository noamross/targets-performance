#!/usr/bin/env bash
# Does check.sh report a failure when something fails, and only then? Needs what check.sh needs, and
# npm and Node. Takes some minutes. Usage: test.sh
# shellcheck disable=SC2016 # the commands expand in the containers
set -uo pipefail
here=$(cd "$(dirname "$0")" && pwd)
work=$(mktemp -d)
trap 'rm -rf "$work"' EXIT

# Make a repository with one file: repo <name> <file> <content>
repo() { mkdir -p "$(dirname "$work/$1/$2")" && printf '%s\n' "$3" >"$work/$1/$2"; }
claude() { repo "$1" .claude/settings.json "{\"hooks\": {\"SessionStart\": [$2]}}"; }
repo plain file ''
repo 'with space' file ''
repo ends x.R 'cat("fine\n"); q("no")'
repo stops x.R 'stop("no")'
repo image Dockerfile $'FROM debian:trixie-slim\nWORKDIR /srv\nRUN touch made\nENTRYPOINT ["false"]'
repo image-fails Dockerfile $'FROM debian:trixie-slim\nRUN false'
repo image-closed Dockerfile $'FROM debian:trixie-slim\nWORKDIR /root/app\nRUN touch made'
repo copilot-hook .github/hooks/x.json \
  '{"version": 1, "hooks": {"sessionStart": [{"type": "command", "bash": "[ -n \"$COPILOT_AGENT_PROMPT\" ] && touch /tmp/made"}]}}'
claude two-hooks '{"hooks": [{"type": "command", "command": "false"}, {"type": "command", "command": "true"}]}'
claude other-hook '{"matcher": "compact", "hooks": [{"type": "command", "command": "false"}]}'
claude async '{"hooks": [{"type": "command", "command": "sleep 2; touch /tmp/made", "async": true}]}'
claude async-fails '{"hooks": [{"type": "command", "command": "false", "async": true}]}'
claude slow-hook '{"hooks": [{"type": "command", "command": "sleep 30; touch /tmp/made", "timeout": 1}]}'
repo copilot-slow .github/hooks/x.json \
  '{"version": 1, "hooks": {"sessionStart": [{"type": "command", "bash": "sleep 30; touch /tmp/made", "timeoutSec": 1}]}}'
claude bad-json '{"hooks": [{"type": "command", "command": "false"}]},'
claude half-second '{"hooks": [{"type": "command", "command": "sleep 30", "timeout": 1.5}]}'
claude rewake '{"hooks": [{"type": "command", "command": "sleep 30; touch /tmp/made", "asyncRewake": true, "timeout": 1}]}'
repo copilot-bad .github/hooks/x.json '{"version": 1,}'
repo image-tmp Dockerfile $'FROM debian:trixie-slim\nWORKDIR /srv\nRUN echo x >/tmp/left'
repo image-root Dockerfile $'FROM debian:trixie-slim\nRUN touch /made'
repo image-slash Dockerfile $'FROM debian:trixie-slim\nWORKDIR /\nRUN touch /made'
repo r6 x.R 'stopifnot(nzchar(system.file(package = "R6")))'
repo quits x.R 'q("no", status = 3)'
repo slow x.R 'Sys.sleep(120)'
repo uncommitted/sub file ''
git -C "$work/uncommitted" init -q
git -C "$work/uncommitted" -c user.name=t -c user.email=t@localhost commit -q --allow-empty -m empty

# Environments with small limits, or broken ones, beside a copy of the check
mkdir "$work/check" && cp "$here"/*.* "$work/check"
jq '. + {
  "test-disk": {"image": "debian:trixie-slim", "cpus": 2, "memory_mib": 2048, "disk_mb": 200},
  "test-tmp": (.lambda + {"tmp_mb": 2}),
  "test-oom": {"image": "agent-vm", "cpus": 2, "memory_mib": 64},
  "test-noproxy": (.claude + {"domains": ["missing.txt"]}),
  "test-limit": (."claude-r" + {"setup_limit_s": 0})
}' "$here/environments.json" >"$work/check/environments.json"

# expect <status and part of the note> <environment> <repository> <setup> <run>
expect() {
  local got
  local dir=$here
  [[ $2 != test-* ]] || dir=$work/check
  got=$(GITHUB_ACTIONS=true WASM_SCRIPT=x.R bash "$dir/check.sh" "$2" "$work/$3" "$4" "$5" 2>"$work/$2-${3//\//-}.log" |
    jq -r '"\(.status) \(.note) \(.denied | join(" "))"')
  if [[ $got == $1* ]]; then echo "ok      $2, $3: $got"; else echo "WRONG   $2, $3, setup '$4', run '$5': got '$got', expected '$1'"; fi
}
wait_for='until [ -e /tmp/made ]; do sleep 1; done'
{
  # In the two commands, any line counts.
  expect 'fail run failed' claude-r plain true $'false\necho done' &
  expect 'fail setup failed' claude-r plain 'false | true' true &
  expect 'fail setup failed' github plain $'false\ntrue' true &
  expect 'pass' claude-r 'with space' 'touch made' 'test -e made' &
  expect 'fail run failed example.com' claude plain true 'curl -fsS https://example.com' &
  wait
  # The repository's hooks run as the agents run them.
  expect 'fail setup failed' claude-r two-hooks true true &
  expect 'pass' claude-r other-hook 'touch made' 'test -e made' &
  expect 'pass' claude-r async false "$wait_for" &
  expect 'fail background hook failed' claude-r async-fails false true &
  expect 'pass' copilot-r copilot-hook false 'test -e /tmp/made' &
  wait
  # Its Dockerfile is used where images run.
  expect 'pass' cloudflare-basic image false 'test -e made' &
  expect 'fail docker build failed' cloudflare-basic image-fails true true &
  expect 'fail an ordinary user cannot read' lambda image-closed true true &
  expect 'pass' lambda plain 'touch made' 'test -e made; test "$(id -u)" != 0' &
  # A workflow step sees what the one before wrote.
  expect 'pass' github plain 'echo "RFLAGS=-O2 -g" >>"$GITHUB_ENV"' 'test "$RFLAGS" = "-O2 -g"' &
  expect 'fail cannot read' github plain 'printf "A<<E\n1\nE\n" >>"$GITHUB_ENV"' true &
  wait
  expect 'pass' webr-node ends '' '' &
  expect 'fail run failed' webr-node stops '' '' &
  expect 'fail run failed: ERROR: no' cloudflare-worker stops '' '' &
  wait
  bash "$here/check.sh" github "$work/missing" true true >/dev/null 2>&1 && echo "WRONG   a missing folder passes"

  # Hooks are stopped at their time limit, and must be readable.
  expect 'pass a hook was stopped after 1 s' claude-r slow-hook false 'test ! -e /tmp/made' &
  expect 'pass a hook was stopped after 1 s' copilot-r copilot-slow false 'test ! -e /tmp/made' &
  expect 'fail cannot read the hooks in .claude/settings.json' claude-r bad-json true true &
  wait
  expect 'fail cannot read the hooks in .github/hooks/x.json' copilot-r copilot-bad true true &
  expect 'pass setup takes longer than 0 s, so it is not cached' test-limit plain 'sleep 1' true &
  expect 'pass  ' test-limit async true true &
  wait
  expect 'pass a hook was stopped after 1.5 s' claude-r half-second true true &
  expect 'pass a hook was stopped after 1 s' claude-r rewake false 'sleep 3; test ! -e /tmp/made' &
  wait
  # Limits of disk, /tmp and memory
  expect 'fail needs' test-disk plain true 'head -c 200000000 /dev/zero >/big; sleep 3; rm /big' &
  expect 'fail /tmp holds' test-tmp plain true 'head -c 4000000 /dev/zero >/tmp/big; sleep 3; rm /tmp/big' &
  expect 'fail out of memory at 64 MiB' test-oom plain 'tail /dev/zero' true &
  wait
  expect 'pass' lambda image-tmp true 'test ! -e /tmp/left; if touch /dev/shm/x; then exit 1; fi' &
  expect 'pass' lambda image-root true 'test -e /made; test "$PWD" = /' &
  expect 'pass' lambda image-slash true 'test -e /made; test "$PWD" = /' &
  wait
  # The agents' machines
  expect 'pass' claude-r plain true \
    'test -s "$SSL_CERT_FILE"; test -s "$NODE_EXTRA_CA_CERTS"; npm view ms version' &
  expect 'pass' copilot-actions plain true 'sudo -n true; sudo env | grep -q ^https_proxy=' &
  expect 'fail the check itself failed: the proxy did not start' test-noproxy plain true true &
  wait
  # Faults in getting the repository, and last lines without a line break
  expect 'fail could not copy the repository' github uncommitted/sub true true &
  expect 'fail could not copy the repository' claude-r uncommitted/sub true true &
  expect 'pass' github plain 'printf X=1 >>"$GITHUB_ENV"; printf /opt/x >>"$GITHUB_PATH"' \
    'test "$X" = 1; [[ $PATH == /opt/x:* ]]' &
  wait
  # WebAssembly
  WASM_PACKAGES=R6 expect 'pass' webr-node r6 '' '' &
  expect 'pass' cloudflare-worker ends '' '' &
  expect 'fail could not build the bundle' cloudflare-worker quits '' '' &
  wait
  expect 'pass' supabase-edge ends '' '' &
  expect 'fail run failed' webr-node quits '' '' &
  wait

  # An interrupted check stops the build.
  WASM_SCRIPT=x.R bash "$here/check.sh" cloudflare-worker "$work/slow" true true >/dev/null 2>&1 &
  check=$!
  for _ in $(seq 60); do pgrep -f 'build.mjs --repo .*--script x.R' >/dev/null && break; sleep 1; done
  sleep 1
  kill $check
  wait $check
  sleep 1
  if pgrep -f 'build.mjs --repo .*--script x.R' >/dev/null; then echo "WRONG   the build outlives the check"
  else echo "ok      the build stops with the check"; fi
  # The temporary folder goes.
  mkdir "$work/bin"
  printf '#!/bin/sh\nd=$(%s "$@") && echo "$d" >>"%s" && echo "$d"\n' "$(command -v mktemp)" "$work/made" >"$work/bin/mktemp"
  chmod +x "$work/bin/mktemp"
  PATH=$work/bin:$PATH GITHUB_ACTIONS=true bash "$here/check.sh" github "$work/plain" true true >/dev/null 2>&1
  if [ -s "$work/made" ] && [ ! -e "$(cat "$work/made")" ]; then echo "ok      no temporary folder is left"
  else echo "WRONG   a temporary folder is left"; fi

  # The proxy's rules, without a network
  docker run --rm -i -v "$here:/check:ro" -e AGENT=claude -e ALLOW_FILES=/check/domains-claude.txt -e OWN_REPO=Own/Name \
    -e PYTHONDONTWRITEBYTECODE=1 --entrypoint python mitmproxy/mitmproxy:12.3.2 - <<'EOF'
import contextlib, io, sys
sys.path.insert(0, "/check")
import allow
from mitmproxy.test import tflow


def said(host, path, header=None):
    flow = tflow.tflow()
    flow.request.host, flow.request.path = host, path
    flow.request.headers["host"] = header or host
    with contextlib.redirect_stdout(io.StringIO()) as out:
        allow.request(flow)
    return out.getvalue().split()[0]


bad = [case for case, want in [
    (("api.github.com", "/repos/Own/Name"), "ALLOW"),
    (("api.github.com", "/repos/own/name/releases"), "ALLOW"),
    (("api.github.com", "/repos/OWN/NAME?x=1"), "ALLOW"),
    (("api.github.com", "/repos/Own/Name-other"), "DENY"),
    (("api.github.com", "/repos/other/name"), "DENY"),
    (("example.com", "/", "github.com"), "DENY"),
    (("github.com", "/", "example.com"), "DENY"),
    (("GitHub.com", "/"), "ALLOW"),
    (("API.github.com", "/repos/other/name"), "DENY"),
    (("github.com", "/repos/other/name", "api.github.com"), "DENY"),
    (("api.github.com", "/repositories/1"), "DENY"),
    (("api.github.com", "/graphql"), "DENY"),
] if said(*case) != want]
print(f"WRONG   allow.py: {bad}" if bad else "ok      allow.py")
EOF
  # shellcheck disable=SC2181
  [ $? = 0 ] || echo "WRONG   the test of allow.py did not run"

  # The workflow's plan step: plan <status> <environments> <required> <run>
  step=$(sed -n '/- id: plan/,/^$/p' "$here/../.github/workflows/r-env-check.yml" | sed '1,/run: |/d')
  plan() {
    local said status=ok
    said=$(cd "$here/.." && ENVIRONMENTS=$2 REQUIRED=$3 RUN=$4 GITHUB_OUTPUT=/dev/null bash -eo pipefail -c "$step" 2>&1) || status=fail
    if [[ "$status $said" == $1* ]]; then echo "ok      plan '$2' '$3' '$4'"; else echo "WRONG   plan '$2' '$3' '$4': $status $said"; fi
  }
  plan ok github github make
  plan ok webr-node '' ''
  plan 'fail jq: error (at check/environments.json:'*'no command' github github ' '
  plan 'fail jq: error (at check/environments.json:'*'no environments' ' ' '' make
} | tee "$work/results"
! grep -q ^WRONG "$work/results"
