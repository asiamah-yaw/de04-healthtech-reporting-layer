# ADR-005: The refresh rebuilds in one transaction and takes an advisory lock, so a second refresh started at the same time stops instead of doubling the numbers

- **Status:** Accepted
- **Date:** 2026-12-03
- **Decision owner:** Yaw Asiamah

## Context

The layer is refreshed on a schedule, and schedules fail or get re-run by hand. Two separate risks: running the refresh again after a failure (it must give the same result), and two refreshes running at the same moment (a scheduled one and a manual one). The second was reproduced (`measurements/tests_race_demo.txt`): two copies of a delete-and-reload, started 3 seconds apart without a lock, left the demo table with 48 rows and 1,109,504 visits instead of 24 and 554,752. Both copies reported success. Cause: at the default isolation level, the second copy's delete waited for the first, then could not see the first copy's newly inserted rows, so it inserted a second full set.

## Decision

`02_refresh.sql` (1) takes `pg_try_advisory_lock` at the start; if another refresh holds it, it records `skipped_already_running` and stops without waiting; (2) writes a `running` log row on its own; (3) deletes and rebuilds every fact, bridge and summary inside one transaction, and marks the run `succeeded` just before the commit. It is a full rebuild, not incremental.

The transaction runs at REPEATABLE READ, so every statement reads the clinical tables as they were at the first one. On a live system, a bill saved half way through the load cannot point to a visit the load has not seen. Just before marking the run `succeeded`, the refresh records what the clinical system held (visits, distinct bills, revenue, latest visit) from that same snapshot, in `refresh_log`, so the health check can compare the layer with it without reading the clinical tables.

## Alternatives considered

### Alternative A: raise the isolation level to serializable and retry

- **How it would work:** one of two overlapping refreshes fails with a serialisation error and is re-run.
- **Why it is attractive:** correct in theory.
- **Why rejected:** only correct if the retry is written and tested; more complex than a lock for a job that should never run twice at once.

### Alternative B: unique keys plus "insert or update"

- **How it would work:** every table has a unique key; two loaders converge on the same rows.
- **Why it is attractive:** strongest under concurrency.
- **Why rejected:** the summary and fact tables do have primary keys, so an overlap would now fail with a duplicate-key error rather than double; but a failure in front of the team is still worse than a clean skip, and the lock makes the intent obvious in the log.

### Alternative C: incremental load by date window

- **How it would work:** reload only recent months.
- **Why it is attractive:** less work each night.
- **Why rejected:** a full rebuild takes 57 s at today's size and 2 min 15 s at three times it (1 min 10 s and 2 min 54 s after the review changes) (20% yearly growth would reach 3x in about six years); readmission flags depend on later visits and would need overlapping windows; and a timestamp watermark can miss rows committed late. Simplicity wins at this size.

## Consequences

- **What this buys:** re-running is safe: a second refresh gives an identical fingerprint (`measurements/tests_refresh_twice_x4.txt`), and a refresh made to fail half way left the layer unchanged, after which a normal re-run brought every health check back to OK (`measurements/tests_crash_then_rerun_sample.txt`); readers see yesterday's numbers or today's, never half (one transaction); two refreshes at once cannot double the numbers (demo, with lock: 24 rows, 554,752).
- **What this costs:** a second refresh started by mistake does nothing, so a missed window is possible; it is visible in `refresh_log` and in the refresh health check (check 3). Deleting and re-inserting all rows leaves dead rows behind that the database's routine clean-up must reclaim.
- **What it costs the client if I am wrong:** a wrong number is more expensive to Dr Mensah than a late one; this design chooses late over wrong.
- **What would make me revisit this:** a refresh taking longer than the overnight window (then incremental loading would be worth its complexity).

## What this survives

- A crash half way: the transaction rolls back, yesterday's numbers stay, and the `running` row left behind is reported as FAIL by `reporting.refresh_health`. The next refresh closes that row as `failed`, so the warning clears once a re-run succeeds. (Testing a real crash showed that, without this, the old row would have kept check 2 on FAIL for ever; the close-off was added to `02_refresh.sql` after the timings were taken and is one update on a table of a few rows.)
- Someone running it by hand during the scheduled run: skipped, logged.
- The clinical data itself: a row count and a fingerprint of every row of all 8 clinical tables are identical before and after two refreshes, one crashed and one normal (`measurements/tests_crash_then_rerun_sample.txt`, steps 1b and 7b).