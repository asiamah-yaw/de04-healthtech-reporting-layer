-- 03_race_demo_setup.sql - a small stand-in for the refresh, to show the race
-- condition the advisory lock prevents (Learning Path 11.2, ADR-005).
-- demo_monthly_visits has NO unique key, like a careless summary table would.
SET search_path TO reporting;
DROP TABLE IF EXISTS demo_monthly_visits;
CREATE TABLE demo_monthly_visits (month_start date, visits integer);
INSERT INTO demo_monthly_visits
SELECT d.month_start, count(*) FROM fact_encounter f JOIN dim_date d ON d.date_key = f.admission_date_key
GROUP BY 1;
SELECT count(*) AS rows, sum(visits) AS total_visits FROM demo_monthly_visits;