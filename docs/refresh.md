# Refresh: schedule, steps, failure handling, who runs it

Flow diagram: `diagrams/refresh_flow.md`. Code: `sql/03_load/02_refresh.sql` (plain, commented SQL, read top to bottom). Decision record: `decisions/ADR-005`.

## Schedule

- **Every night at 02:00**, after the day's clinical activity and well before the first morning meeting.
- **Run by the scheduler that already exists on the database server** (cron on Linux, Task Scheduler on Windows). No new product.
- **Duration (measured on the lab server):** 57 seconds at today's volume, 2 minutes 15 seconds at three times it; after the review changes (REPEATABLE READ and recording the clinical figures), 1 minute 10 seconds and 2 minutes 54 seconds. Even at 20% growth a year this stays far inside the overnight window.
- **Freshness:** reports show data up to the previous night.

Example cron entry (Linux database host):

```
0 2 * * *  psql -d healthtech -v ON_ERROR_STOP=1 -f /path/to/sql/03_load/02_refresh.sql >> /var/log/reporting_refresh.log 2>&1
```

## Morning alert (06:30, its own job)

`sql/06_improvement/03_alert_if_unhealthy.sql` reads the health check and ends with an error (psql exits with a non-zero code) if any check is FAIL, or if the last refresh is not OK: it failed, or there has been no successful refresh in the last 26 hours. If all is well it prints one line and exits normally.

It runs as **its own job at 06:30**, not straight after the refresh. If the night's refresh never ran at all (the server was off, or the job did not start), a check attached to the refresh would not run either; a separate morning job still runs and catches "no refresh last night".

Linux (cron): the alert's output is shown only when it fails, so cron emails it to the job owner (as it already does for job output on a server with mail set up) only when there is a problem:

```
30 6 * * *  psql -d healthtech -X -q -f /path/to/sql/06_improvement/03_alert_if_unhealthy.sql > /var/log/reporting_alert.log 2>&1 || cat /var/log/reporting_alert.log
```

Windows (Task Scheduler), the same thing:

```
schtasks /create /tn "Reporting layer morning alert" /sc daily /st 06:30 /tr "psql -d healthtech -X -q -f C:\path\to\sql\06_improvement\03_alert_if_unhealthy.sql"
```

Task Scheduler then shows the job's last result as failed (a non-zero code instead of 0); where the server already sends notices for failed tasks, the team receives one. No new product either way.

Always run the alert with `-f`, as above: tested, if it is included in another script with `\i`, the error stops the file but psql still exits 0. Tested on the sample database (`measurements/improvement_alert_test_sample.txt`): healthy, exit code 0; a crashed refresh, exit code 3; no successful refresh for 2 days, exit code 3; every test change rolled back.

## Order of steps (and why in this order)

| # | Step | Why here |
|---|---|---|
| 1 | Take the advisory lock; if already held, log `skipped_already_running` and stop | Two refreshes at once can double the numbers (demo in `measurements/tests_race_demo.txt`) |
| 1b | Mark any earlier run still logged as `running` as `failed` | This run holds the lock, so such a run must have crashed; closing it lets the health check clear after a successful re-run |
| 2 | Log `running` (saved on its own) | If anything later crashes, this note stays behind for the health check |
| 3 | `BEGIN` at REPEATABLE READ | Everything below appears to readers at once, or not at all; and every statement reads the clinical tables as they were at the first one, so a bill saved half way through the load cannot point to a visit the load has not seen |
| 4 | Dimensions: specialties, departments, patients, diagnosis codes (standardised), procedures, dates | Facts point at them, so they come first |
| 5 | Provider history: close versions whose department changed, open new ones | Must be done before visits are matched to provider versions |
| 6 | `fact_encounter`: every visit, plus readmission flags | The grain; everything else depends on it |
| 7 | `fact_billing`: every distinct bill (exact duplicates once; unlinked bills under Unknown) | Needs the visit's specialty |
| 8 | Bridges: visit to diagnoses, visit to procedures | |
| 9 | Four summary tables (Q1 to Q4) | Built from the facts just loaded |
| 10 | Record what the clinical system held (visits, bills, revenue, latest visit) | Same snapshot as the load; the health check compares with these and never reads clinical by day |
| 11 | Mark the run `succeeded`, `COMMIT` | Readers switch to the new numbers here |
| 12 | Refresh statistics, release the lock | So the database plans the next queries well |

Dimensions before facts, the same order every time, so two parts of the load can never wait on each other in a circle (deadlock).

## What happens on failure

- **Any error stops the script** (`ON_ERROR_STOP`) and the transaction rolls back: **reports keep showing yesterday's complete numbers**, never a half-loaded mix.
- The `running` row stays in `reporting.refresh_log`, so `reporting.refresh_health` shows **FAIL** on check 1 at once, and on check 2 if the run is still marked running after an hour. So a crashed run is caught straight away by check 1 (last attempt did not succeed) and by the 06:30 morning alert, not only on the following run; check 2 is only the extra "still running after an hour" signal.
- **Fix:** read the error in the scheduler's log, fix the cause, and simply **run the refresh again**. It is safe to run any number of times (`measurements/tests_refresh_twice_x4.txt`: identical fingerprint before and after). The re-run closes the failed run in the log, and the health check returns to all OK.
- **Tested with a real failure** (`.\run_crash_test.ps1`, output in `measurements/tests_crash_then_rerun_sample.txt`): a refresh stopped half way left the layer identical, the health check showed FAIL, and a normal re-run brought every check back to OK.
- If someone starts a refresh while another is running, the second one does nothing and says so; no harm done.

## Who can run it

- **Scheduled:** the server's scheduler, nightly.
- **By hand:** anyone on the clinical informatics team with access to the reporting schema:
  `psql -d healthtech -v ON_ERROR_STOP=1 -f sql/03_load/02_refresh.sql`
- **Checking it worked:** `SELECT * FROM reporting.refresh_health;` (all OK = good).
- **One-time setup only** (new server): `sql/02_layer/01_reporting_schema.sql`, then `sql/03_load/01_backfill_provider_history.sql`, then the refresh. Re-running the schema script drops provider history, so it is not part of the nightly job.
- **Upgrading an existing layer:** `sql/02_layer/02_add_refresh_snapshot_columns.sql` adds the four columns where each refresh records what the clinical system held. It drops nothing and is safe to run twice.
- **Production:** `sql/02_layer/03_production_roles.sql` creates a loader role that can only read clinical and write reporting, and a reader role that can only read reporting (ADR-006).