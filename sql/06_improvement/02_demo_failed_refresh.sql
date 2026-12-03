-- 02_demo_failed_refresh.sql - shows the health check catching a problem.
-- Simulates what a crash half way through a refresh leaves behind: a log row still
-- marked "running" from two hours ago. Run the health check, see FAIL, then clean up.
SET search_path TO reporting;
INSERT INTO refresh_log (started_at, status, notes)
VALUES (now() - interval '2 hours', 'running', 'DEMO: simulated crashed refresh');
SELECT * FROM refresh_health ORDER BY check_no;
DELETE FROM refresh_log WHERE notes = 'DEMO: simulated crashed refresh';
SELECT 'demo row removed' AS cleanup;