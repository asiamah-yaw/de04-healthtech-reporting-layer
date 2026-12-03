-- 01_refresh_health.sql - IMPROVEMENT BEYOND THE BRIEF: a refresh health check.
--
-- The problem: the reporting layer is only useful if it is up to date and agrees with
-- the clinical system. If a nightly refresh fails, or quietly loads the wrong numbers,
-- the first person to notice today would be someone reading a wrong report in a meeting.
-- Dr Mensah already distrusts being told the data is "fine".
--
-- What this builds: one view, reporting.refresh_health, that answers in one line each:
--   * Did the last refresh succeed, and when?          (stale or failed refresh)
--   * Is a refresh stuck or did one crash half way?    ("running" for too long)
--   * Did someone try to run two at once?              (skipped runs, ADR-005)
--   * Does the layer still agree with the clinical system? (visits, bills, revenue)
--   * Is the layer missing recent visits?              (latest visit date vs source)
-- Each line says OK, WARN or FAIL, with the numbers behind it.
--
-- Install once:  psql -d healthtech_x4 -f sql/06_improvement/01_refresh_health.sql
-- Use any time:  SELECT * FROM reporting.refresh_health;

SET search_path TO reporting;

CREATE OR REPLACE VIEW refresh_health AS
WITH last_ok AS (
    SELECT max(finished_at) AS at FROM refresh_log WHERE status = 'succeeded'
), last_try AS (
    SELECT * FROM refresh_log WHERE status <> 'skipped_already_running'
    ORDER BY run_id DESC LIMIT 1
), stuck AS (
    -- a run still marked "running" more than an hour after it started crashed or hung
    SELECT count(*) AS n, min(started_at) AS since
    FROM refresh_log WHERE status = 'running' AND started_at < now() - interval '1 hour'
), skipped AS (
    SELECT count(*) AS n FROM refresh_log
    WHERE status = 'skipped_already_running' AND started_at > now() - interval '7 days'
), dup AS (
    SELECT count(*) AS n, coalesce(sum(charge_amount), 0) AS value
    FROM (SELECT charge_amount, row_number() OVER (PARTITION BY encounter_id, charge_amount, billed_at
                                                  ORDER BY billing_id) AS copy_no
          FROM clinical.billing) x WHERE copy_no > 1
), src AS (
    SELECT (SELECT count(*) FROM clinical.encounters)                      AS visits,
           (SELECT count(*) FROM clinical.billing) - (SELECT n FROM dup)   AS bills,
           (SELECT sum(charge_amount) FROM clinical.billing) - (SELECT value FROM dup) AS revenue,
           (SELECT max(admission_date) FROM clinical.encounters)           AS latest_visit
), lyr AS (
    SELECT (SELECT count(*) FROM fact_encounter)          AS visits,
           (SELECT count(*) FROM fact_billing)            AS bills,
           (SELECT sum(revenue) FROM agg_revenue_month)   AS revenue,
           (SELECT max(d.full_date) FROM fact_encounter f JOIN dim_date d ON d.date_key = f.admission_date_key) AS latest_visit
)
SELECT 1 AS check_no, 'Last refresh' AS check_name,
       CASE WHEN t.status = 'succeeded' AND o.at > now() - interval '26 hours' THEN 'OK'
            WHEN t.status = 'succeeded' THEN 'WARN'
            ELSE 'FAIL' END AS status,
       format('last attempt #%s %s at %s; last success %s ago',
              t.run_id, t.status, to_char(t.started_at, 'YYYY-MM-DD HH24:MI'),
              coalesce(to_char(now() - o.at, 'DD "days" HH24 "h" MI "min"'), 'never')) AS detail
FROM last_try t, last_ok o
UNION ALL
SELECT 2, 'Stuck or crashed refresh',
       CASE WHEN s.n = 0 THEN 'OK' ELSE 'FAIL' END,
       CASE WHEN s.n = 0 THEN 'no refresh left half-finished'
            ELSE format('%s run(s) still marked running since %s', s.n, to_char(s.since, 'YYYY-MM-DD HH24:MI')) END
FROM stuck s
UNION ALL
SELECT 3, 'Overlapping refresh attempts (last 7 days)',
       CASE WHEN k.n = 0 THEN 'OK' ELSE 'WARN' END,
       format('%s attempt(s) stopped by the lock because another refresh was running', k.n)
FROM skipped k
UNION ALL
SELECT 4, 'Visits: layer vs clinical',
       CASE WHEN l.visits = s.visits THEN 'OK' ELSE 'FAIL' END,
       format('clinical %s, layer %s, difference %s', s.visits, l.visits, s.visits - l.visits)
FROM src s, lyr l
UNION ALL
SELECT 5, 'Bills: layer vs clinical (after removing exact duplicates)',
       CASE WHEN l.bills = s.bills THEN 'OK' ELSE 'FAIL' END,
       format('clinical %s, layer %s, difference %s', s.bills, l.bills, s.bills - l.bills)
FROM src s, lyr l
UNION ALL
SELECT 6, 'Revenue: layer vs clinical',
       CASE WHEN l.revenue = s.revenue THEN 'OK' ELSE 'FAIL' END,
       format('clinical %s, layer %s, difference %s', s.revenue, l.revenue, s.revenue - l.revenue)
FROM src s, lyr l
UNION ALL
SELECT 7, 'Most recent visit present in the layer',
       CASE WHEN l.latest_visit = s.latest_visit THEN 'OK' ELSE 'WARN' END,
       format('clinical latest visit %s, layer latest visit %s', s.latest_visit, l.latest_visit)
FROM src s, lyr l;

-- Show it straight away
SELECT * FROM refresh_health ORDER BY check_no;