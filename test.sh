#!/bin/bash
set -e
cd "$(dirname "$0")"
DB=$(mktemp); sqlite3 "$DB" < schema.sql
sqlite3 "$DB" "INSERT INTO study_log VALUES ('2026-12-05','physics',60),('2026-12-06','physics',30),('2026-12-10','maths',45),('2026-12-11','maths',20),('2026-12-12','physics',15);"
# 2026-12-05 is Saturday: week 1 = Dec 5..11, week 2 starts Dec 12
r=$(sqlite3 "$DB" "SELECT week_start||':'||subject||':'||minutes FROM week_totals ORDER BY 1")
exp=$'2026-12-05:maths:65\n2026-12-05:physics:90\n2026-12-12:physics:15'
[ "$r" = "$exp" ] || { echo "FAIL week_totals: $r"; exit 1; }
if sqlite3 "$DB" "INSERT INTO study_log VALUES ('2026-12-13','x',0)" 2>/dev/null; then echo "FAIL check constraint"; exit 1; fi
echo "study sql tests passed"
