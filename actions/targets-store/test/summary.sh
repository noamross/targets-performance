#!/usr/bin/env bash
# Does ../save/summary.sh say what happened? With the files of a store of targets 1.12.1, shortened.
set -euo pipefail
here=$(cd "$(dirname "$0")" && pwd)
store=$(mktemp -d)
trap 'rm -rf "$store"' EXIT
mkdir "$store/meta"
cat >"$store/meta/progress" <<'END'
name|type|parent|branches|progress
data|stem|data|0|skipped
slow|stem|slow|0|dispatched
slow|stem|slow|0|completed
fails|stem|fails|0|dispatched
fails|stem|fails|0|errored
part|pattern|part|2|dispatched
part_1|branch|part|0|dispatched
part_1|branch|part|0|completed
part_2|branch|part|0|dispatched
part_2|branch|part|0|errored
part|pattern|part|2|errored
late|stem|late|0|dispatched
END
cat >"$store/meta/meta" <<'END'
name|type|data|seconds|warnings|error
data|stem|18c324537c95393c|99||of an earlier run
slow|stem|dba7a06617b4fb52|70.203||
slow|stem|dba7a06617b4fb52|1.203||
fails|stem||0.006||simply wrong
part_1|branch|8afaa1be4ee92684|0.305|careful|
part_2|branch||0.311||second line <b>bold</b> & `x`
part|pattern|0aaa2097669b6522|0.616||
END
diff - <(bash "$here/../save/summary.sh" "$store") <<'END' && echo "ok    failures and times"
### targets: 2 built, 1 up to date, 2 failed, 1 not finished

| Failed | Why |
|---|---|
| `fails` | simply wrong |
| `part_2` | second line &lt;b>bold&lt;/b> &amp; `x` |

Longest: `slow` 1.2 s, `part_1` 0.3 s
END
sed -i.bak '3,$d' "$store/meta/progress"
diff - <(bash "$here/../save/summary.sh" "$store") <<'END' && echo "ok    nothing to do"
### targets: 0 built, 1 up to date

END
for i in $(seq 30); do echo "many_$i|stem|many_$i|0|errored"; done >>"$store/meta/progress"
many=$(bash "$here/../save/summary.sh" "$store")
[ "$(grep -c many_ <<<"$many")" = 20 ] && grep -qx 'and 10 more' <<<"$many" && echo "ok    many failures"
