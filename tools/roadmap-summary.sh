#!/bin/sh
# Count the rows in docs/roadmap and rewrite the summary table in ROADMAP.md.
set -eu
cd "$(dirname "$0")/.."
table=$(awk -F'|' '
    FNR == 1 { file = FILENAME; sub(/.*\//, "", file); order[++n] = file }
    /^\| *[A-Z]+-[0-9]+ *\|/ {
        line = $0; gsub(/\\\|/, "", line); split(line, c, "|")
        s = c[6]; gsub(/^ +| +$/, "", s)
        if (s != "not started" && s != "partial" && s != "working" && s != "client-tested" && s != "left out") {
            print FILENAME ":" FNR ": bad status \"" s "\"" > "/dev/stderr"; bad = 1; next
        }
        count[file, s]++; total[file]++; all[s]++; sum++
    }
    END {
        if (bad) exit 1
        print "| Area | Items | Client-tested | Working | Partial | Not started | Left out |"
        print "|---|---:|---:|---:|---:|---:|---:|"
        for (i = 1; i <= n; i++) { f = order[i]; if (!total[f]) continue
            t = f; sub(/\.md$/, "", t)
            printf "| [%s](docs/roadmap/%s) | %d | %d | %d | %d | %d | %d |\n", t, f, total[f], count[f, "client-tested"], count[f, "working"], count[f, "partial"], count[f, "not started"], count[f, "left out"] }
        printf "| **Total** | **%d** | **%d** | **%d** | **%d** | **%d** | **%d** |\n", sum, all["client-tested"], all["working"], all["partial"], all["not started"], all["left out"]
    }' docs/roadmap/*.md)
new=$(mktemp)
rows=$(mktemp)
printf '%s\n' "$table" > "$rows"
awk -v rows="$rows" '
    /<!-- summary:begin -->/ { print; while ((getline line < rows) > 0) print line; skip = 1 }
    /<!-- summary:end -->/ { skip = 0 }
    !skip' ROADMAP.md > "$new"
cat "$new" > ROADMAP.md
rm -f "$new" "$rows"
printf '%s\n' "$table"
