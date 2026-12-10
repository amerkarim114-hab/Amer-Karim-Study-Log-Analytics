-- Amer Karim Study Log Analytics: schema.
--
-- One row per study session. Days are plain ISO dates (YYYY-MM-DD), because a
-- study log cares about which calendar day a session happened on, not the
-- clock time. Weeks start on Saturday, the Egyptian school week, so the week of
-- Saturday 2026-12-05 runs to Friday 2026-12-11.
--
-- Load it with:  sqlite3 study.db < schema.sql

CREATE TABLE IF NOT EXISTS study_log (
  day     TEXT    NOT NULL,
  subject TEXT    NOT NULL,
  minutes INTEGER NOT NULL CHECK (minutes > 0 AND minutes <= 1440),
  note    TEXT,
  CHECK (day GLOB '[0-9][0-9][0-9][0-9]-[0-9][0-9]-[0-9][0-9]'),
  CHECK (length(subject) BETWEEN 1 AND 40),
  CHECK (subject = lower(subject))
);

CREATE INDEX IF NOT EXISTS study_log_day_idx     ON study_log (day);
CREATE INDEX IF NOT EXISTS study_log_subject_idx ON study_log (subject);

-- Minutes per subject per week, weeks starting Saturday.
-- strftime('%w') is 0 for Sunday and 6 for Saturday, so (w + 1) % 7 is the
-- number of days to step back to reach the Saturday that starts the week.
CREATE VIEW IF NOT EXISTS week_totals AS
  SELECT date(day, '-' || ((CAST(strftime('%w', day) AS INTEGER) + 1) % 7) || ' days') AS week_start,
         subject,
         SUM(minutes) AS minutes
  FROM study_log
  GROUP BY week_start, subject;

-- Every day that has at least one session.
CREATE VIEW IF NOT EXISTS streak_days AS
  SELECT DISTINCT day FROM study_log;

-- Total minutes and last session date per subject.
CREATE VIEW IF NOT EXISTS subject_totals AS
  SELECT subject,
         SUM(minutes) AS minutes,
         COUNT(*)     AS sessions,
         MIN(day)     AS first_day,
         MAX(day)     AS last_day
  FROM study_log
  GROUP BY subject;
