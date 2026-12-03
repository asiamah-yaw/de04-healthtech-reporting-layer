# HealthTech Analytics: reporting layer (DE04 Data Modeling and Storage)

A separate reporting layer, on the same PostgreSQL 16.15 server, that answers four leadership questions in **2 to 3 milliseconds** at today's volume and at three times it, **without touching the clinical system**. Before it, the same questions took 2 to 40 seconds; readmission never finished when written the obvious way, and still took 14 seconds at 3x when written well.

**Grain of the central table: one row of `fact_encounter` is one patient visit (encounter).**

## Deliverables

| # | Deliverable | Where |
|---|---|---|
| 1 | Written diagnosis: four questions as-is with timings, findings ranked by risk | [`data_findings.md`](data_findings.md), queries in [`sql/01_before/`](sql/01_before), checks in [`sql/00_profiling/`](sql/00_profiling), answers in [`measurements/answers/`](measurements/answers) |
| 2 | Reporting layer: ERDs, DDL, load and refresh, four questions re-answered with timings at x4 and x12 | [`diagrams/`](diagrams), [`sql/02_layer/`](sql/02_layer), [`sql/03_load/`](sql/03_load), [`sql/04_after/`](sql/04_after), [`measurement_report.md`](measurement_report.md), change request [`sql/07_change_request/`](sql/07_change_request), [`docs/layer_explained.md`](docs/layer_explained.md), [`docs/refresh.md`](docs/refresh.md) |
| 3 | Decision notes: 6 ADRs and the NoSQL memo | [ADR-001 grain](decisions/ADR-001-grain-one-row-per-encounter.md), [ADR-002 diagnosis-procedure bridge](decisions/ADR-002-diagnosis-procedure-bridge.md), [ADR-003 what is pre-computed](decisions/ADR-003-precompute-answers-at-question-grain.md), [ADR-004 provider department history](decisions/ADR-004-provider-department-history-type2.md), [ADR-005 safe refresh](decisions/ADR-005-idempotent-refresh-with-advisory-lock.md), [ADR-006 separate schema](decisions/ADR-006-separate-schema-same-database.md), [NoSQL memo](decisions/nosql_memo.md) |
| 4 | One-page memo to Dr Mensah | [`client_memo.md`](client_memo.md) |
| 5 | Improvement beyond the brief, built | [`improvement.md`](improvement.md), [`sql/06_improvement/`](sql/06_improvement) |

## Results at a glance (warm median; full method in the measurement report)

| Question | Before x4 / x12 | Indexes only x4 / x12 | Reporting layer x4 / x12 |
|---|---|---|---|
| Q1 Busy-ness by specialty, month, visit type | 3.0 s / 14.1 s | 7.0 s / 16.7 s | 3.0 ms / 2.8 ms |
| Q2 Diagnosis and procedure combinations | 4.8 s / 40.3 s | 4.4 s / 38.2 s | 2.2 ms / 2.3 ms |
| Q3 Readmission rate by specialty | > 10 min written the obvious way; 3.5 s / 14.0 s written well | 4.2 s / 14.6 s | 2.6 ms / 2.1 ms |
| Q4 Revenue by specialty and month | 2.0 s / 6.0 s | 2.5 s / 8.8 s | 2.0 ms / 1.9 ms |
| Change request CR-1 (new question, no schema change) | | | 241 ms / 754 ms |
| Nightly refresh | | | 1 min 10 s / 2 min 54 s (earlier runs in the measurement report) |

Without the summary tables, straight from the fact tables (ADR-003's alternative, `sql/08_facts_direct/`), Q1 and Q2 take 11.3 s and 16.9 s at x12; Q3 and Q4 stay under 2 seconds. Full figures in the [measurement report](measurement_report.md).

## Repository map

```
data_findings.md, measurement_report.md, client_memo.md, improvement.md   deliverables
decisions/            ADR-001 to ADR-006, nosql_memo.md
docs/                 layer_explained.md (non-DBA walkthrough), refresh.md (schedule, steps, failure, who runs it)
diagrams/             erd_source.md, erd_reporting_layer.md, refresh_flow.md (render on GitHub)
sql/00_profiling/     the query behind every finding: P01 to P21, and P22 in its own file so the saved
                      P01 to P21 outputs still match their script; P22 runs on the sample because
                      its finding quotes sample figures
sql/01_before/        Q1 to Q4 on the clinical schema as it is, plus q3b: readmission written well (one pass)
sql/02_layer/         reporting schema DDL (star schema); 02_add_refresh_snapshot_columns.sql (upgrade); 03_production_roles.sql
sql/03_load/          one-time provider history back-fill; the nightly refresh
sql/04_after/         Q1 to Q4 on the reporting layer
sql/05_index_only/    the "just add indexes" alternative, on a throwaway copy
sql/06_improvement/   refresh health check, a failure demo, and the 06:30 morning alert
sql/07_change_request/ a new question answered with no schema change (LO4)
sql/08_facts_direct/  ADR-003's alternative: the four questions straight from the fact tables, timed
sql/tests/            13 correctness checks, run-twice fingerprint, race-condition demo, clinical data fingerprint, production roles check
measurements/         every timing run (results.csv), query plans, profiling, test output, answers/
*.ps1                 timing and test scripts (table below)
docker-compose.yml, .env.example, requirements.txt, scale_up.py, schema.sql, load.sql, data/   environment and clinical extract
```

| Script | Purpose |
|---|---|
| `measure.ps1` | Times one SQL file: 1 cold run, then warm runs; appends to `measurements/results.csv`. Called by the scripts below |
| `run_before.ps1` | Times Q1 to Q4 on the clinical schema as it is, at x4 and x12 |
| `run_after.ps1` | Times Q1 to Q4 on the reporting layer, at x4 and x12 |
| `run_index_only.ps1` | Times the "just add indexes" alternative on a throwaway copy |
| `save_answers.ps1` | Saves the answers themselves (not just their timings) to `measurements/answers/` |
| `run_crash_test.ps1` | Sample only: a refresh made to fail half way, then re-run |
| `run_review_checks.ps1` | The review additions: snapshot health check, well-written readmission and facts-direct timings, roles check, crash test |

## How to run everything (Windows PowerShell)

The `docker compose` and `psql` lines work the same on Linux or macOS; the `.ps1` timing scripts are PowerShell.

```powershell
# 1. Server (1 CPU, 1 GB, shared_buffers=128MB): set your own password in .env
copy .env.example .env
#    set your own strong password in .env before the first docker compose up
docker compose up -d
docker compose ps                     # wait for (healthy)

# 2. Clinical extract: sample, then x4 (default) and x12 (3x default) in their own databases
docker compose exec db psql -U healthtech -d healthtech -v ON_ERROR_STOP=1 -f schema.sql
docker compose exec db psql -U healthtech -d healthtech -v ON_ERROR_STOP=1 -f load.sql
python -m venv .venv                  # a separate Python environment for this lab only
.\.venv\Scripts\Activate.ps1          # (Linux or macOS: source .venv/bin/activate)
pip install -r requirements.txt       # tested with Python 3.15.2
python scale_up.py                    # -> scaled/x4
python scale_up.py --factor 12        # -> scaled/x12
docker compose exec db createdb -U healthtech healthtech_x4
docker compose exec -w /lab/scaled/x4 db psql -U healthtech -d healthtech_x4 -v ON_ERROR_STOP=1 -f /lab/schema.sql
docker compose exec -w /lab/scaled/x4 db psql -U healthtech -d healthtech_x4 -v ON_ERROR_STOP=1 -f /lab/load.sql
docker compose exec db createdb -U healthtech healthtech_x12
docker compose exec -w /lab/scaled/x12 db psql -U healthtech -d healthtech_x12 -v ON_ERROR_STOP=1 -f /lab/schema.sql
docker compose exec -w /lab/scaled/x12 db psql -U healthtech -d healthtech_x12 -v ON_ERROR_STOP=1 -f /lab/load.sql

# 3. Before timings and profiling
.\run_before.ps1
docker compose exec -T db psql -U healthtech -d healthtech_x4 -X -f /lab/sql/00_profiling/profile_checks.sql
docker compose exec -T db psql -U healthtech -d healthtech -X -f /lab/sql/00_profiling/p22_procedure_provider.sql
docker compose exec -T db psql -U healthtech -d healthtech_x4 -X -f /lab/sql/01_before/q3b_readmission_rate_window.sql

# 4. Build the reporting layer (per database)
docker compose exec -T db psql -U healthtech -d healthtech_x4 -X -q -f /lab/sql/02_layer/01_reporting_schema.sql
docker compose exec -T db psql -U healthtech -d healthtech_x4 -X -f /lab/sql/03_load/01_backfill_provider_history.sql
docker compose exec -T db psql -U healthtech -d healthtech_x4 -X -q -f /lab/sql/03_load/02_refresh.sql
docker compose exec -T db psql -U healthtech -d healthtech_x4 -X -f /lab/sql/06_improvement/01_refresh_health.sql
docker compose exec -T db psql -U healthtech -d healthtech_x4 -X -q -f /lab/sql/06_improvement/03_alert_if_unhealthy.sql   # the morning alert; schedule in docs/refresh.md

# 5. After timings, checks, alternative
.\run_after.ps1
docker compose exec -T db psql -U healthtech -d healthtech_x4 -X -f /lab/sql/tests/01_layer_checks.sql
.\run_index_only.ps1                  # after sql/05_index_only/00_setup_index_only_copy.sql
.\save_answers.ps1                    # needs the layer built on healthtech (sample) too
.\run_crash_test.ps1                  # sample only: refresh fails half way, then is re-run
.\run_review_checks.ps1               # review additions: snapshot health check, q3b and facts-direct timings, roles, crash test
```

PowerShell blocks scripts by default; run `Set-ExecutionPolicy -Scope Process Bypass` once per terminal.

**Password and port:** the password is for this local lab server only; choose your own in `.env`, which git ignores and which is never committed. The server listens on port 5433 of this computer only (`127.0.0.1:${HOST_PORT:-5433}:5432` in `docker-compose.yml`), so nothing on the network can reach it. 5433 rather than the usual 5432 because 5432 was already taken on the lab machine; if 5433 is taken on yours, set `HOST_PORT` to a free port in `.env` (see `.env.example`) rather than editing the compose file. Every script talks to the database through `docker compose exec`, so the port only matters for outside tools such as a database viewer.

## Checked from a clean copy

The public repo was cloned into an empty PostgreSQL 16.15 on a separate Linux machine (no Docker) and built from scratch on the sample data, following the steps above: clinical load, layer, provider history back-fill, refresh, health check. All 13 tests passed, all 7 health checks were OK, and the four answers were identical, row for row, to the saved files in `measurements/answers/`. The same run found that a crashed refresh left a "running" note that kept health check 2 on FAIL even after a successful re-run; the refresh now closes it (ADR-005), confirmed on the lab server by `run_crash_test.ps1` (`measurements/tests_crash_then_rerun_sample.txt`). After the review fixes, the same clean-copy run was repeated: all 13 tests passed, all 7 health checks were OK, and the answers were identical to the saved files.

## Notes

- `scale_up.py` was written for this engagement because it was not supplied with the extract; how it grows the data, and the one side effect (readmission rates rise with size), is explained at the top of the script and in the measurement report.
- The default factor is 4 (138,688 sample visits become 554,752, the brief's "about half a million"); three times the default is 12.