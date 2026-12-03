-- 03_race_demo_refresh.sql - one "refresh" of the demo table WITHOUT the lock.
-- It empties and refills the table inside one transaction (idempotent when run alone),
-- with a 15-second pause in the middle so a second copy can start while it runs.
SET search_path TO reporting;
BEGIN;
DELETE FROM demo_monthly_visits;
SELECT pg_sleep(15) AS paused;       -- pretend the rebuild takes a while
INSERT INTO demo_monthly_visits
SELECT d.month_start, count(*) FROM fact_encounter f JOIN dim_date d ON d.date_key = f.admission_date_key
GROUP BY 1;
COMMIT;
SELECT count(*) AS rows, sum(visits) AS total_visits FROM demo_monthly_visits;