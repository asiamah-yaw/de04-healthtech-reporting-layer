-- 03_race_demo_refresh_locked.sql - the same demo refresh WITH the fix used by
-- 02_refresh.sql: take an advisory lock first; if another copy holds it, stop.
SET search_path TO reporting;
SELECT pg_try_advisory_lock(20260402) AS got_lock \gset
\if :got_lock
\else
    \echo 'Another demo refresh is already running. This one did nothing.'
    \quit
\endif
BEGIN;
DELETE FROM demo_monthly_visits;
SELECT pg_sleep(15) AS paused;       -- pretend the rebuild takes a while
INSERT INTO demo_monthly_visits
SELECT d.month_start, count(*) FROM fact_encounter f JOIN dim_date d ON d.date_key = f.admission_date_key
GROUP BY 1;
COMMIT;
-- Advisory locks taken this way belong to the session: if anything stops between COMMIT
-- and this line, even a crash, the lock is released automatically when the session ends.
SELECT pg_advisory_unlock(20260402);
SELECT count(*) AS rows, sum(visits) AS total_visits FROM demo_monthly_visits;