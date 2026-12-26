#!/usr/bin/env bash
# Does host.sh give up on a tunnel whose name never works, and open another? Uses a fake
# cloudflared and a fake curl; needs jq. Run in a container from the repository root:
#   docker run --rm -v "$PWD:/repo:ro" gha-parallel-test bash /repo/gha-parallel/tests/test_host.sh
set -uo pipefail
bin=$(mktemp -d) && cd "$bin" && export PATH="$bin:$PATH" GITHUB_ENV=$bin/env TUNNEL_WAIT=2
cat >cloudflared <<'FAKE'
#!/usr/bin/env bash
echo try >>"$(dirname "$0")/tries"
echo "https://name-$(wc -l <"$(dirname "$0")/tries" | tr -d ' ').trycloudflare.com"
exec sleep 60
FAKE
cat >curl <<'FAKE'
#!/usr/bin/env bash
case "$*" in *name-"$WORKS".*) echo '{"Answer":[1]}' ;; *) echo '{}' ;; esac
FAKE
chmod +x cloudflared curl
failed=0
check() { [ "$2" = "$3" ] && echo "ok: $1" || { echo "FAIL: $1: $2, expected $3"; failed=1; }; }

WORKS=2 timeout 20 bash /repo/gha-parallel/experiments/host.sh cloudflare >log 2>&1
check "ends well when the second name works" $? 0
check "address of the second tunnel" "$(cat rendezvous.txt 2>/dev/null)" name-2.trycloudflare.com
check "the same address for later steps" "$(cat env 2>/dev/null)" ADDRESS=name-2.trycloudflare.com
check "only one tunnel stays open" "$(pgrep -fc 'sleep 60')" 1

rm -f tries env rendezvous.txt; pkill -f 'sleep 60'
WORKS=none timeout 20 bash /repo/gha-parallel/experiments/host.sh cloudflare >log 2>&1
check "fails when no name works" $? 1
check "three tries" "$(wc -l <tries | tr -d ' ')" 3
exit $failed
