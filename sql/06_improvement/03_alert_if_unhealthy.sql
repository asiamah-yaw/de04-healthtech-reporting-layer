-- 03_alert_if_unhealthy.sql - turns the health check into an alert, with no new product.
--
-- Scheduled as its own morning job (for example 06:30), separate from the 02:00 refresh,
-- so it also catches a refresh that never ran at all (server off, job not started).
-- It ends with an error, so psql exits with a non-zero code, when:
--   * any health check is FAIL, or
--   * check 1 (last refresh) is not OK: the last attempt failed, or there has been no
--     successful refresh in the last 26 hours ("no refresh last night").
-- The scheduler then marks the job as failed and, where the server already emails job
-- output, sends the message below to the team. If all is well it prints one line.
-- Reads only reporting.refresh_health, which never reads the clinical tables.
--
-- Run:  psql -d healthtech -X -q -f sql/06_improvement/03_alert_if_unhealthy.sql
-- Always run it with -f, as above. Tested: included in another script with \i, the
-- error stops this file but psql still exits 0, so the scheduler would see success.
\set ON_ERROR_STOP on

DO $$
DECLARE
    problems text;
BEGIN
    SELECT string_agg(format('check %s "%s" is %s (%s)', check_no, check_name, status, detail),
                      '; ' ORDER BY check_no)
      INTO problems
      FROM reporting.refresh_health
     WHERE status = 'FAIL' OR (check_no = 1 AND status <> 'OK');

    IF problems IS NOT NULL THEN
        RAISE EXCEPTION 'REPORTING LAYER NOT HEALTHY. Do not quote today''s report figures until this is fixed. %', problems
              USING HINT = 'Read the refresh log, fix the cause, re-run sql/03_load/02_refresh.sql (safe to re-run), then run this check again.';
    END IF;
END
$$;

\echo 'Reporting layer healthy: last refresh succeeded within 26 hours and no health check is FAIL.'
