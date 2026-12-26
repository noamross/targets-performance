#!/usr/bin/env bash
# Says in Markdown what targets did in the last run: summary.sh <store>
set -euo pipefail
# targets adds a line to its files for every change, so the last one of a name counts. Errors in
# meta/meta can be from earlier runs.
awk -F'|' '
  function text(x) {gsub(/&/, "\\&amp;", x); gsub(/</, "\\&lt;", x); return x}
  FNR == 1 {file++; for (i = 1; i <= NF; i++) column[file $i] = i; next}
  file == 1 {if ($2 != "pattern") {if (!($1 in state)) name[++n] = $1; state[$1] = $NF}; next}
  $1 in state {why[$1] = $column["2error"]; seconds[$1] = $column["2seconds"]}
  END {
    for (i = 1; i <= n; i++) count[state[name[i]]]++
    printf "### targets: %d built, %d up to date", count["completed"], count["skipped"]
    if (count["errored"]) printf ", %d failed", count["errored"]
    if (count["dispatched"]) printf ", %d not finished", count["dispatched"]
    print "\n"
    for (i = 1; i <= n; i++) if (state[name[i]] == "errored" && ++shown <= 20) {
      if (shown == 1) print "| Failed | Why |\n|---|---|"
      printf "| `%s` | %s |\n", name[i], text(why[name[i]])
    }
    if (shown > 20) print "\nand " shown - 20 " more"
    if (shown) print ""
    for (rank = 1; rank <= 5; rank++) {
      longest = ""
      for (i = 1; i <= n; i++)
        if (state[name[i]] == "completed" && (longest == "" || seconds[name[i]] + 0 > seconds[longest] + 0)) longest = name[i]
      if (longest == "") break
      printf "%s`%s` %.1f s", (rank == 1 ? "Longest: " : ", "), longest, seconds[longest]
      delete state[longest]
    }
    if (rank > 1) print ""
  }' "$1/meta/progress" "$1/meta/meta"
