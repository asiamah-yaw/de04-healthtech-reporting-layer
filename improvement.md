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
| 4 | Visits: layer vs clinical | counts differ |
| 5 | Bills: layer vs clinical | counts differ after removing exact duplicates |
| 6 | Revenue: layer vs clinical | totals differ by any amount |
| 7 | Most recent visit | the newest visit in the clinical system is missing from the layer |

It works because the refresh writes "running" to its log before it starts and "succeeded" only in its final transaction: a crash leaves the "running" note behind, while yesterday's numbers stay in place. The next refresh closes that note as "failed", so once a re-run succeeds the check clears by itself.

**Evidence that it works** (`measurements/`):
- `improvement_health_x4.txt`, `improvement_health_x12.txt`: all seven OK; at x12 the layer matches the clinical system to the cent (3,172,816,636.92).
- `improvement_demo_failure_x4.txt`: `02_demo_failed_refresh.sql` simulates a crashed refresh; checks 1 and 2 turn FAIL ("1 run(s) still marked running"), and the demo removes its own test row.
- `tests_crash_then_rerun_sample.txt` (`.\run_crash_test.ps1`): a real refresh stopped half way; the layer's fingerprint is unchanged, check 1 turns FAIL, and a normal re-run brings all seven checks back to OK. This test found one flaw, now fixed: the crashed run's "running" note was never closed, so an hour later check 2 would have shown FAIL for ever even after a successful re-run.

**To show the team:** `SELECT * FROM reporting.refresh_health ORDER BY check_no;` (all OK), then run `sql/06_improvement/02_demo_failed_refresh.sql` and watch checks 1 and 2 turn FAIL.

## What it is worth to Efua

- **She hears about a failed or wrong refresh before a meeting does.** One line each morning replaces "is the data fine?" with "here is the proof it matches, to the cent".
- **It answers her distrust directly:** the layer is reconciled against the clinical system every time anyone looks, not once at hand-over.
- **It removes single-person dependence:** anyone on her team can read it and knows whether to re-run the refresh, which is safe to run again.

## What it cost

- About one hour to build and test; one view and one demo script, plain SQL, no new product.
- Running it reads the clinical visit and bill tables once (a few seconds at today's size), so it should be run outside clinical peak hours, for example straight after the nightly refresh.
- Limits: it reports, it does not send alerts (that would need an email or messaging service, a new product this year); it checks totals, not every row.