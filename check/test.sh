#!/usr/bin/env bash
# Does check.sh report a failure when something fails, and only then? Needs what check.sh needs, and
# npm and Node. Takes about a minute. Usage: test.sh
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

# expect <status and part of the note> <environment> <repository> <setup> <run>
expect() {
  local got
  got=$(GITHUB_ACTIONS=true WASM_SCRIPT=x.R bash "$here/check.sh" "$2" "$work/$3" "$4" "$5" 2>"$work/$2-$3.log" |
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
} | tee "$work/results"
! grep -q ^WRONG "$work/results"
