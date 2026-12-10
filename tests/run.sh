#!/bin/sh
# Test suite for the study-log tool. Runs against throwaway databases.
#
#   sh tests/run.sh          from the repository root
set -u
cd "$(dirname "$0")/.." || exit 1
# The tool is called through sh so the suite does not depend on the file's
# executable bit surviving a copy (GitHub's web editor drops it).
TOOL="sh bin/study-log"
WORK=$(mktemp -d)
trap 'rm -rf "$WORK"' EXIT

pass=0
fail=0

ok()   { pass=$((pass + 1)); }
bad()  { fail=$((fail + 1)); echo "not ok - $1"; [ -n "${2:-}" ] && echo "    got: $2"; [ -n "${3:-}" ] && echo "    want: $3"; }

assert_eq() { # name got want
  if [ "$2" = "$3" ]; then ok; else bad "$1" "$2" "$3"; fi
}
assert_contains() { # name haystack needle
  case $2 in *"$3"*) ok ;; *) bad "$1" "$2" "contains $3" ;; esac
}
assert_not_contains() {
  case $2 in *"$3"*) bad "$1" "$2" "must not contain $3" ;; *) ok ;; esac
}
assert_exit() { # name got want
  if [ "$2" = "$3" ]; then ok; else bad "$1 (exit)" "$2" "$3"; fi
}
assert_json() { # name text
  if printf '%s' "$2" | python3 -m json.tool >/dev/null 2>&1; then ok; else bad "$1 (json)" "$2" "valid JSON"; fi
}

# ---------------------------------------------------------------- init
DB=$WORK/study.db
out=$($TOOL init "$DB" 2>&1); code=$?
assert_exit "init exits 0" "$code" 0
assert_contains "init says where" "$out" "$DB"
assert_eq "init creates the file" "$([ -f "$DB" ] && echo yes)" "yes"
out=$($TOOL init "$DB" 2>&1); code=$?
assert_exit "init twice is safe" "$code" 0

# ---------------------------------------------------------------- add
out=$($TOOL add "$DB" 2026-12-05 physics 60 "electricity chapter" 2>&1); code=$?
assert_exit "add exits 0" "$code" 0
assert_eq "add stores the row" "$(sqlite3 "$DB" 'SELECT day||" "||subject||" "||minutes FROM study_log;')" "2026-12-05 physics 60"
assert_eq "add keeps the note" "$(sqlite3 "$DB" 'SELECT note FROM study_log;')" "electricity chapter"

out=$($TOOL add "$DB" 2026-02-30 physics 30 2>&1); code=$?
assert_exit "a date that does not exist is refused" "$code" 1
assert_contains "and it says why" "$out" "not a date"

out=$($TOOL add "$DB" 2026-12-05 physics 0 2>&1); code=$?
assert_exit "zero minutes is refused" "$code" 1
out=$($TOOL add "$DB" 2026-12-05 physics 1441 2>&1); code=$?
assert_exit "more than a day is refused" "$code" 1
out=$($TOOL add "$DB" 2026-12-05 "Physics!" 30 2>&1); code=$?
assert_exit "a subject with punctuation is refused" "$code" 1
assert_contains "and it says what a subject may be" "$out" "not a subject"
# The schema itself refuses a zero minute session, whatever writes to it.
if sqlite3 "$DB" "INSERT INTO study_log (day,subject,minutes) VALUES ('2026-12-05','physics',0);" 2>/dev/null; then
  bad "the schema refuses zero minutes"
else
  ok
fi
if sqlite3 "$DB" "INSERT INTO study_log (day,subject,minutes) VALUES ('05-12-2026','physics',30);" 2>/dev/null; then
  bad "the schema refuses a non ISO date"
else
  ok
fi
assert_eq "refused rows were not stored" "$(sqlite3 "$DB" 'SELECT COUNT(*) FROM study_log;')" "1"

# ---------------------------------------------------------------- week boundaries
# 2026-12-05 is a Saturday, so the week runs Sat 05 .. Fri 11.
$TOOL add "$DB" 2026-12-11 maths 20 >/dev/null
$TOOL add "$DB" 2026-12-12 maths 10 >/dev/null
weeks=$(sqlite3 "$DB" "SELECT week_start||' '||subject||' '||minutes FROM week_totals ORDER BY week_start, subject;")
assert_contains "Friday stays in the Saturday week" "$weeks" "2026-12-05 maths 20"
assert_contains "Saturday opens a new week" "$weeks" "2026-12-12 maths 10"

# ---------------------------------------------------------------- report
out=$($TOOL report "$DB" --as-of 2026-12-14 2>&1)
assert_contains "report shows the week column" "$out" "week"
assert_contains "report shows physics for its week" "$out" "2026-12-05   physics"
out=$($TOOL report "$DB" --as-of 2026-12-14 --weeks 1 2>&1)
assert_not_contains "one week hides the older week" "$out" "2026-12-05   physics"
assert_contains "one week still shows the newest" "$out" "2026-12-12   maths"
out=$($TOOL report "$DB" --json --as-of 2026-12-14 2>&1)
assert_json "report --json is valid JSON" "$out"
assert_contains "report --json carries a week" "$out" '"week_start":"2026-12-12"'

# ---------------------------------------------------------------- streak
S=$WORK/streak.db
$TOOL init "$S" >/dev/null
for d in 2026-12-01 2026-12-02 2026-12-03 2026-12-06 2026-12-07 2026-12-08 2026-12-09; do
  $TOOL add "$S" "$d" physics 30 >/dev/null
done
out=$($TOOL streak "$S" --as-of 2026-12-10 2>&1)
assert_contains "current streak counts the recent run" "$out" "current streak    4 day(s) since 2026-12-06"
assert_contains "longest streak is the 4 day run" "$out" "longest streak    4 day(s)"
assert_contains "the older run is not the longest" "$out" "2026-12-06..2026-12-09"
assert_contains "gap since the last day" "$out" "(1 day(s) ago)"
assert_contains "study days are counted" "$out" "days with study   7"
out=$($TOOL streak "$S" --json --as-of 2026-12-10 2>&1)
assert_json "streak --json is valid JSON" "$out"
assert_contains "streak json current" "$out" '"current_streak":4'
assert_contains "streak json longest" "$out" '"longest_streak":4'
assert_contains "streak json gap" "$out" '"days_since_last":1'
# One more day closes the gap into a single 8 day run.
$TOOL add "$S" 2026-12-10 physics 30 >/dev/null
out=$($TOOL streak "$S" --json --as-of 2026-12-10 2>&1)
assert_contains "the run now reaches five days" "$out" '"longest_streak":5'
assert_contains "and it is the current run" "$out" '"current_streak":5'

# ---------------------------------------------------------------- neglected
N=$WORK/neg.db
$TOOL init "$N" >/dev/null
$TOOL add "$N" 2026-12-07 physics 30 >/dev/null   # 7 days before 12-14
$TOOL add "$N" 2026-12-08 maths 30 >/dev/null     # 6 days before 12-14
$TOOL add "$N" 2026-11-01 chemistry 20 >/dev/null # 43 days before 12-14
out=$($TOOL neglected "$N" --days 7 --as-of 2026-12-14 2>&1)
assert_contains "exactly 7 days counts as neglected" "$out" "physics"
assert_not_contains "6 days does not" "$out" "maths"
out=$($TOOL neglected "$N" --days 7 --as-of 2026-12-14 2>&1)
assert_contains "a long forgotten subject is listed at 7 days" "$out" "chemistry"
assert_contains "and the 7 day one is listed too" "$out" "physics"
out=$($TOOL neglected "$N" --json --days 7 --as-of 2026-12-14 2>&1)
assert_json "neglected --json is valid JSON" "$out"
assert_contains "neglected json rows" "$out" '"subject":"physics"'

# ---------------------------------------------------------------- balance and top
B=$WORK/bal.db
$TOOL init "$B" >/dev/null
$TOOL add "$B" 2026-12-13 physics 60 >/dev/null
$TOOL add "$B" 2026-12-13 maths 30 >/dev/null
$TOOL add "$B" 2026-12-14 chemistry 10 >/dev/null
$TOOL add "$B" 2026-12-01 physics 999 >/dev/null   # outside the 7 day window
out=$($TOOL balance "$B" --days 7 --as-of 2026-12-14 2>&1)
assert_contains "balance window starts 6 days back" "$out" "2026-12-08 to 2026-12-14"
assert_contains "balance shares physics at 60%" "$out" "60.0%"
assert_contains "balance total excludes the old day" "$out" "total                     100"
out=$($TOOL balance "$B" --days 7 --as-of 2026-12-14 --json 2>&1)
assert_json "balance --json is valid JSON" "$out"
assert_contains "balance json total" "$out" '"total_minutes":100'
out=$($TOOL top "$B" --limit 2 2>&1)
assert_contains "top lists the biggest first" "$out" "physics"
assert_eq "top honours the limit" "$(printf '%s\n' "$out" | tail -n +2 | wc -l | tr -d ' ')" "2"
out=$($TOOL top "$B" --json 2>&1)
assert_json "top --json is valid JSON" "$out"

# ---------------------------------------------------------------- check
out=$($TOOL check "$B" --as-of 2026-12-14 2>&1); code=$?
assert_exit "a clean log checks clean" "$code" 0
assert_contains "and says so" "$out" "no problems"
D=$WORK/dirty.db
$TOOL init "$D" >/dev/null
sqlite3 "$D" "INSERT INTO study_log (day,subject,minutes) VALUES
  ('2026-12-06','physics',30),('2026-12-06','physics',30),('2026-12-20','maths',45),('2026-12-21','maths',800),('2026-12-21','chemistry',800);" 2>/dev/null
out=$($TOOL check "$D" --as-of 2026-12-14 2>&1); code=$?
assert_exit "a dirty log fails the check" "$code" 1
assert_contains "duplicates are named" "$out" "duplicate session 2026-12-06 physics x2"
assert_contains "future dates are named" "$out" "future date 2026-12-20 maths"
assert_contains "more than 24h in a day is named" "$out" "over 24h in a day 2026-12-21"
assert_contains "the count is reported" "$out" "problem(s) in 5 session(s)"
out=$($TOOL check "$D" --json --as-of 2026-12-14 2>/dev/null)
assert_json "check --json is valid JSON" "$out"
assert_contains "check json reports failure" "$out" '"ok":false'

# ---------------------------------------------------------------- import
I=$WORK/imp.db
$TOOL init "$I" >/dev/null
out=$($TOOL import "$I" tests/fixtures/sessions.csv 2>&1); code=$?
assert_exit "import with bad rows exits 1" "$code" 1
assert_contains "import counts what it kept" "$out" "imported 5 sessions"
assert_contains "import counts what it skipped" "$out" "skipped 3"
assert_contains "a bad date is reported with its line" "$out" "skipped line 7"
assert_eq "the header row is not a session" "$(sqlite3 "$I" "SELECT COUNT(*) FROM study_log WHERE subject='date';")" "0"
assert_eq "an upper case subject is normalised" "$(sqlite3 "$I" "SELECT COUNT(*) FROM study_log WHERE subject='further maths';")" "1"
assert_eq "a zero minute row never lands" "$(sqlite3 "$I" "SELECT COUNT(*) FROM study_log WHERE minutes=0;")" "0"
out=$($TOOL import "$I" tests/fixtures/sessions.csv --json 2>/dev/null)
assert_json "import --json is valid JSON" "$out"

# ---------------------------------------------------------------- export round trip
E=$WORK/round.db
$TOOL export "$I" > "$WORK/dump.csv"
$TOOL init "$E" >/dev/null
$TOOL import "$E" "$WORK/dump.csv" >/dev/null 2>&1
assert_eq "export then import keeps the minutes" \
  "$(sqlite3 "$E" 'SELECT SUM(minutes) FROM study_log;')" "$(sqlite3 "$I" 'SELECT SUM(minutes) FROM study_log;')"
assert_eq "and keeps the session count" \
  "$(sqlite3 "$E" 'SELECT COUNT(*) FROM study_log;')" "$(sqlite3 "$I" 'SELECT COUNT(*) FROM study_log;')"

# ---------------------------------------------------------------- usage and failures
$TOOL nonsense >/dev/null 2>&1; assert_exit "an unknown command is a usage error" "$?" 2
$TOOL add "$WORK/nope.db" 2026-12-05 physics 30 >/dev/null 2>&1
assert_exit "a missing database is refused" "$?" 1
$TOOL report >/dev/null 2>&1; assert_exit "report without a database is a usage error" "$?" 2
$TOOL streak "$S" --weeks x >/dev/null 2>&1; assert_exit "a non-numeric window is a usage error" "$?" 2
$TOOL --help >/dev/null 2>&1; assert_exit "help exits 0" "$?" 0

echo
echo "$pass passed, $fail failed"
[ "$fail" -eq 0 ] || exit 1
