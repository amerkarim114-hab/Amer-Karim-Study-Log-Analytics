<!-- ak-author -->
<p align="center">
  <a href="https://eng-amer-karim.vercel.app"><img src="author.png" width="88" height="88" alt="Eng. Amer Karim"></a><br>
  <a href="https://eng-amer-karim.vercel.app"><b>Eng. Amer Karim</b> — Senior 2027 · One Day or Day One</a>
</p>

---

# Amer Karim Study Log Analytics

A study log kept in SQLite and queried from the shell. It answers the questions a student actually asks: how much did I study this week, which subject have I been avoiding, and is my time balanced?

Live page: https://amerkarim114-hab.github.io/Amer-Karim-Study-Log-Analytics/

Weeks start on Saturday, because that is the Egyptian school week: the week of Saturday 2026-12-05 runs to Friday 2026-12-11. Every query below follows that rule.

## What it does

- `report` weekly totals per subject, for the last N weeks, with the week's total next to each subject.
- `streak` the current run of consecutive study days, the longest run, and how many days ago the last session was.
- `neglected` subjects with no session in the last N days, with how long it has been and how much they have in total.
- `balance` each subject's share of the minutes in a window, so one subject cannot quietly eat the week.
- `top` subjects by total minutes.
- `check` data problems: impossible minutes, dates that are not ISO dates, dates in the future, duplicate sessions on the same day and subject, more than 24 hours in one day, untidy subject names. Exits 1 when it finds any, so it can guard a CI job or a cron import.
- `add`, `import` (CSV), `export` (CSV) to keep the log.

Every command takes `--json`. Exit codes: 0 fine, 1 a refused insert or a failed check, 2 a usage error.

## Install

Needs `sqlite3` and a POSIX shell. Nothing else, no packages, no network. Call it as `sh bin/study-log`: GitHub's web editor does not keep the file's executable bit, so the examples here do not rely on it.

```sh
git clone https://github.com/amerkarim114-hab/Amer-Karim-Study-Log-Analytics
cd Amer-Karim-Study-Log-Analytics
sh bin/study-log init study.db
```

Or load the schema yourself, which is all `init` does:

```sh
sqlite3 study.db < schema.sql
```

## Use

```sh
$ sh bin/study-log add study.db 2026-12-05 physics 60 "electricity chapter"
logged 60 minutes of physics on 2026-12-05

$ sh bin/study-log report study.db --as-of 2026-12-14
week         subject               minutes   week-total
2026-12-12   maths                      50           50
2026-12-05   further maths              30          135
2026-12-05   physics                   105          135

$ sh bin/study-log streak study.db --as-of 2026-12-14
as of 2026-12-14
last session      2026-12-12 (2 day(s) ago)
current streak    1 day(s) since 2026-12-12
longest streak    2 day(s)  2026-12-05..2026-12-06
days with study   3

$ sh bin/study-log neglected study.db --days 7 --as-of 2026-12-14
subject              last-session days-ago  minutes
further maths        2026-12-05          9       30
physics              2026-12-06          8      105

$ sh bin/study-log balance study.db --days 14 --as-of 2026-12-14
2026-12-01 to 2026-12-14
subject               minutes   share
physics                   105   56.8%
maths                      50   27.0%
further maths              30   16.2%
total                     185

$ sh bin/study-log check study.db --as-of 2026-12-14
no problems in 4 session(s)

$ sh bin/study-log streak study.db --json --as-of 2026-12-14
{"ok":true,"as_of":"2026-12-14","last_day":"2026-12-12","days_since_last":2,"current_streak":1,"current_start":"2026-12-12","longest_streak":2,"longest_span":"2026-12-05..2026-12-06","study_days":3}
```

`--as-of DATE` treats DATE as today, which is what makes the output testable and reproducible. Without it the tool uses the real date.

### Importing

```sh
$ sh bin/study-log import study.db my-log.csv
imported 5 sessions, skipped 3
```

Rows are `date,subject,minutes[,note]`. A header row starting with `date` is skipped. Quoted fields are read properly, so a note may contain a comma. Subject names are lowercased and trimmed, minutes must be 1..1440, and dates must be real calendar dates: a row that fails is reported on stderr with its line number and the import exits 1, but the good rows are still stored.

### The schema

```sql
CREATE TABLE study_log (
  day     TEXT    NOT NULL,
  subject TEXT    NOT NULL,
  minutes INTEGER NOT NULL CHECK (minutes > 0 AND minutes <= 1440),
  note    TEXT,
  CHECK (day GLOB '[0-9][0-9][0-9][0-9]-[0-9][0-9]-[0-9][0-9]'),
  CHECK (length(subject) BETWEEN 1 AND 40),
  CHECK (subject = lower(subject))
);
```

Plus the views `week_totals` (minutes per subject per week, weeks starting Saturday), `streak_days` and `subject_totals`. The views are usable on their own from `sqlite3` if you would rather write your own queries.

## How it is checked

`sh tests/run.sh` runs 73 assertions against throwaway databases:

- the week boundary: a Friday session stays in the week that started the Saturday before, a Saturday session opens a new week
- the `--weeks` window hides older weeks
- streaks: current run, longest run, the gap since the last session, and a day that bridges two runs into one
- `neglected` at the threshold: exactly 7 days counts, 6 does not
- `balance` shares and the window total, with a session just outside the window excluded
- `check` on a clean log (exit 0) and a dirty one (exit 1, naming duplicates, future dates and more than 24 hours in a day)
- `import`: header skipped, upper case normalised, bad date and zero minutes skipped with the right counts, and a round trip through `export`
- the schema itself refusing zero minutes and a non ISO date
- usage errors exiting 2, and every `--json` payload parsed with `python3 -m json.tool`

CI runs the same suite on every push, plus `sh -n` syntax checks, ShellCheck at error severity, a schema load into a fresh database, a demo-data build, and a smoke run of every command.

## Deploy

The page is static and served from the repository root on GitHub Pages, so there is no build step. `tools/gen_demo.sh` creates a throwaway database, fills it with a two week log, runs the tool, and writes `demo_data.json` and the data block in `index.html`. After changing the tool, run `sh tools/gen_demo.sh` and commit the result: a wrong number in the tool shows up as a wrong number on the page.

## Integrations

None. No API keys, no accounts, no network calls, in the tool or in the tests.

## Limits worth knowing

- It is a log and a set of queries, not a planner: it does not know what you meant to study, only what you recorded.
- `neglected` measures days since the last session, not whether the time spent was enough.
- The date arithmetic uses SQLite's `date()` and `julianday()`, so it works in whole days with no time zones involved. A session belongs to the day you wrote down.
- The importer expects one session per line. It does not read Excel files or a Google Sheet directly.

## Licence

MIT, see LICENSE. Built by Amer Karim.
