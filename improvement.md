# Improvement beyond the brief: refresh health check

## The problem it solves

The reporting layer is only worth having if it is up to date and agrees with the clinical system. If a nightly refresh fails, crashes half way, is started twice, or loads the wrong totals, nothing today would tell anyone; the first person to notice would be whoever reads a wrong number in a meeting. Dr Mensah has already cancelled one contract over numbers nobody could check, and distrusts being told the data is "fine".

## What I built

`sql/06_improvement/01_refresh_health.sql` creates one view, `reporting.refresh_health`. Anyone can read it at any time with `SELECT * FROM reporting.refresh_health;`. It gives seven lines, each OK, WARN or FAIL with the numbers behind it:

| # | Check | FAIL / WARN when |
|---|---|---|
| 1 | Last refresh | last attempt did not succeed (FAIL) or last success older than 26 hours (WARN) |
| 2 | Stuck or crashed refresh | a run still marked "running" after an hour: the refresh died half way |
| 3 | Overlapping attempts | a second refresh was stopped by the lock in the last 7 days |
| 4 | Visits: layer vs clinical at last refresh | counts differ |
| 5 | Bills: layer vs clinical at last refresh | counts differ, with exact duplicates counted once |
| 6 | Revenue: layer vs clinical at last refresh | totals differ by any amount |
| 7 | Most recent visit present in the layer | the newest visit the clinical system held at the last refresh is missing from the layer |

It works because the refresh writes "running" to its log before it starts and "succeeded" only in its final transaction: a crash leaves the "running" note behind, while yesterday's numbers stay in place. The next refresh closes that note as "failed", so once a re-run succeeds the check clears by itself.

For checks 4 to 7, the refresh records what the clinical system held, from the same moment it loads from, and the health check compares the layer with those figures. It never reads the clinical tables, so it is safe to look at any time of day, and new visits arriving after the night's refresh do not raise false alarms.

**What an independent review changed:** the first version compared the layer with the live clinical tables. On a live system that would show FAIL every morning, because new visits arrive after 02:00, and it would read the clinical system during the day. It now compares with the recorded figures. Evidence for both halves is in `measurements/tests_health_check_isolation_sample.txt`: the database's own record of what the view depends on lists 5 reporting tables and 0 clinical tables, so new clinical data cannot affect it; and a visit removed from the layer, inside a transaction that was then rolled back, turned check 4 to FAIL (difference 1) and back to OK after the rollback. Both halves were also tested directly on a separate test server: a new visit added to clinical after the refresh left every check OK; a visit removed from the layer turned check 4 to FAIL.

**Evidence that it works** (`measurements/`):
- `improvement_health_x4.txt`, `improvement_health_x12.txt`: all seven OK; at x12 the layer matches what the clinical system held at the last refresh to the cent (3,172,816,636.92).
- `tests_health_check_isolation_sample.txt`: the view depends on no clinical table, and a visit lost from the layer is caught (rolled back afterwards).
- `improvement_demo_failure_x4.txt`: `02_demo_failed_refresh.sql` simulates a crashed refresh; checks 1 and 2 turn FAIL ("1 run(s) still marked running"), and the demo runs inside a transaction that is rolled back, so nothing is left behind even if it is interrupted.
- `tests_crash_then_rerun_sample.txt` (`.\run_crash_test.ps1`): a real refresh stopped half way; the layer's fingerprint is unchanged, check 1 turns FAIL, and a normal re-run brings all seven checks back to OK. This test found one flaw, now fixed: the crashed run's "running" note was never closed, so an hour later check 2 would have shown FAIL for ever even after a successful re-run.

**The morning alert: it tells people, so nobody has to remember to look.** `sql/06_improvement/03_alert_if_unhealthy.sql` runs as its own job at 06:30 on the scheduler the server already has. If any check is FAIL, or the last refresh failed or did not happen in the last 26 hours, it ends with an error naming the failing checks and saying not to quote that day's figures; the scheduler marks the job as failed and, where the server already sends job emails, emails that message. It runs separately from the 02:00 refresh so that it also catches a refresh that never ran at all. Schedule lines for cron and Task Scheduler are in `docs/refresh.md`. Tested on the sample database (`measurements/improvement_alert_test_sample.txt`): healthy, exit code 0; a crashed refresh, exit code 3; no successful refresh for 2 days, exit code 3; each test change was inside a transaction that was discarded, and the health check was all OK afterwards.

**To show the team:** `SELECT * FROM reporting.refresh_health ORDER BY check_no;` (all OK), then run `sql/06_improvement/02_demo_failed_refresh.sql` and watch checks 1 and 2 turn FAIL.

## What it is worth to Efua

- **She hears about a failed or missing refresh before an analyst or a meeting does.** By 06:30 the team is told if last night's refresh failed or never ran, with a plain instruction not to quote that day's figures, instead of someone finding a wrong number mid-meeting.
- **One line replaces "is the data fine?".** Each morning it replaces "is the data fine?" with "here is the proof it matches what the clinical system held last night, to the cent".
- **It answers her distrust directly:** the layer is reconciled against the clinical system at every refresh, not once at hand-over, and anyone can see the result at any time.
- **It removes single-person dependence:** anyone on her team can read it and knows whether to re-run the refresh, which is safe to run again.

## What it cost

- About one hour to build and test the view; one view, one alert script and one demo script, plain SQL, no new product; the alert uses the scheduler the server already has.
- Reading it touches only the reporting tables.
- Limits: the alert reaches people only through what the server's scheduler already does (a failed job, and an email where job emails are already set up); it checks totals, not every row.