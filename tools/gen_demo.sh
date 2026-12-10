#!/bin/sh
# Build demo_data.json for the live page from a seeded database.
#
# Every number on the page comes from the tool itself: this script creates a
# throwaway database, fills it with a realistic study log, runs the tool, and
# writes the JSON the page reads. A bug in the tool shows up as a wrong number
# on the page.
#
#   sh tools/gen_demo.sh [--out demo_data.json] [--db /tmp/demo.db]
set -eu
cd "$(dirname "$0")/.." || exit 1
TOOL=./bin/study-log
OUT=demo_data.json
DB=$(mktemp -d)/demo.db

while [ $# -gt 0 ]; do
  case $1 in
    --out) OUT=$2; shift ;;
    --out=*) OUT=${1#--out=} ;;
    --db) DB=$2; shift ;;
    --db=*) DB=${1#--db=} ;;
    *) echo "usage: gen_demo.sh [--out FILE] [--db FILE]" >&2; exit 2 ;;
  esac
  shift
done

rm -f "$DB"
"$TOOL" init "$DB" >/dev/null

# Two weeks of a real-ish log: physics and maths heavy, chemistry neglected.
for row in \
  "2026-12-05 physics 60" "2026-12-05 further-maths 30" \
  "2026-12-06 physics 45" "2026-12-06 maths 40" \
  "2026-12-07 chemistry 35" "2026-12-07 physics 25" \
  "2026-12-08 maths 50" "2026-12-08 further-maths 20" \
  "2026-12-09 physics 55" \
  "2026-12-10 maths 45" "2026-12-10 chemistry 25" \
  "2026-12-11 physics 30" \
  "2026-12-12 maths 60" "2026-12-12 physics 40" \
  "2026-12-13 further-maths 35" "2026-12-13 maths 30"
do
  set -- $row
  "$TOOL" add "$DB" "$1" "$2" "$3" >/dev/null
done

report=$("$TOOL" report "$DB" --weeks 4 --as-of 2026-12-14 --json)
streak=$("$TOOL" streak "$DB" --as-of 2026-12-14 --json)
neglected=$("$TOOL" neglected "$DB" --days 3 --as-of 2026-12-14 --json)
balance=$("$TOOL" balance "$DB" --days 14 --as-of 2026-12-14 --json)
top=$("$TOOL" top "$DB" --limit 5 --json)

python3 - "$OUT" <<PY
import json, sys
out = sys.argv[1]
data = {
    "report": json.loads('''$report''')["rows"],
    "streak": json.loads('''$streak'''),
    "neglected": json.loads('''$neglected''')["rows"],
    "balance": json.loads('''$balance''')["rows"],
    "balance_window": {"from": json.loads('''$balance''')["from"], "to": json.loads('''$balance''')["to"],
                       "total_minutes": json.loads('''$balance''')["total_minutes"]},
    "top": json.loads('''$top''')["rows"],
}
with open(out, "w") as f:
    json.dump(data, f, indent=1, sort_keys=True)
    f.write("\\n")
print("wrote", out, "with", len(data["report"]), "report rows and", len(data["balance"]), "subjects")
PY
