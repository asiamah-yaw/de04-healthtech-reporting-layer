-- 02_demo_failed_refresh.sql - shows the health check catching a problem.
-- Simulates what a crash half way through a refresh leaves behind: a log row still
-- marked "running" from two hours ago. Run the health check, see FAIL.
-- All of it runs inside one transaction that is rolled back, so nothing can be left
-- behind, even if the demo is interrupted half way (the session ends and the
-- uncommitted row goes with it).
SET search_path TO reporting;
BEGIN;
INSERT INTO refresh_log (started_at, status, notes)
VALUES (now() - interval '2 hours', 'running', 'DEMO: simulated crashed refresh');
SELECT * FROM refresh_health ORDER BY check_no;
ROLLBACK;
SELECT CASE WHEN count(*) = 0 THEN 'demo row removed' ELSE 'demo row LEFT BEHIND' END AS cleanup
FROM refresh_log WHERE notes = 'DEMO: simulated crashed refresh';
