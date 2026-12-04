-- Amer Karim Study Log Analytics (SQL / SQLite): weekly totals (weeks start Saturday) and streaks.
CREATE TABLE IF NOT EXISTS study_log (day TEXT NOT NULL, subject TEXT NOT NULL, minutes INTEGER NOT NULL CHECK (minutes > 0));
CREATE VIEW IF NOT EXISTS week_totals AS
  SELECT date(day, '-' || ((CAST(strftime('%w', day) AS INTEGER) + 1) % 7) || ' days') AS week_start,
         subject, SUM(minutes) AS minutes
  FROM study_log GROUP BY week_start, subject;
CREATE VIEW IF NOT EXISTS streak_days AS
  SELECT DISTINCT day FROM study_log;
