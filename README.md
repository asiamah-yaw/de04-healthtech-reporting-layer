# HealthTech Analytics: reporting layer (DE04 Data Modeling and Storage)

A separate reporting layer, on the same PostgreSQL 16.15 server, that answers four leadership questions in about **2 milliseconds** at today's volume and at three times it, **without touching the clinical system**. Before it, the same questions took 2 to 40 seconds, and readmission did not finish in 10 minutes.

**Grain of the central table: one row of `fact_encounter` is one patient visit (encounter).**

## Deliverables

| # | Deliverable | Where |
|---|---|---|
| 1 | Written diagnosis: four questions as-is with timings, findings ranked by risk | [`data_findings.md`](data_findings.md), queries in [`sql/01_before/`](sql/01_before), checks in [`sql/00_profiling/`](sql/00_profiling), answers in [`measurements/answers/`](measurements/answers) |
| 2 | Reporting layer: ERDs, DDL, load and refresh, four questions re-answered with timings at x4 and x12 | [`diagrams/`](diagrams), [`sql/02_layer/`](sql/02_layer), [`sql/03_load/`](sql/03_load), [`sql/04_after/`](sql/04_after), [`measurement_report.md`](measurement_report.md), change request [`sql/07_change_request/`](sql/07_change_request), [`docs/layer_explained.md`](docs/layer_explained.md), [`docs/refresh.md`](docs/refresh.md) |
| 3 | Decision notes: 6 ADRs and the NoSQL memo | [`decisions/`](decisions) |
| 4 | One-page memo to Dr Mensah | [`client_memo.md`](client_memo.md) |
| 5 | Improvement beyond the brief, built | [`improvement.md`](improvement.md), [`sql/06_improvement/`](sql/06_improvement) |

## Results at a glance (warm median; full method in the measurement report)

| Question | Before x4 / x12 | Indexes only x4 / x12 | Reporting layer x4 / x12 |
|---|---|---|---|
| Q1 Busy-ness by specialty, month, visit type | 3.0 s / 14.1 s | 7.0 s / 16.7 s | 3.0 ms / 2.8 ms |
| Q2 Diagnosis and procedure combinations | 4.8 s / 40.3 s | 4.4 s / 38.2 s | 2.2 ms / 2.3 ms |
| Q3 Readmission rate by specialty | > 10 min / > 10 min | 4.2 s / 14.6 s | 2.6 ms / 2.1 ms |
| Q4 Revenue by specialty and month | 2.0 s / 6.0 s | 2.5 s / 8.8 s | 2.0 ms / 1.9 ms |
| Change request CR-1 (new question, no schema change) | | | 241 ms / 754 ms |
| Nightly refresh | | | 57 s / 2 min 15 s |

## Repository map

```
data_findings.md, measurement_report.md, client_memo.md, improvement.md   deliverables
decisions/            ADR-001 to ADR-006, nosql_memo.md
docs/                 layer_explained.md (non-DBA walkthrough), refresh.md (schedule, steps, failure, who runs it)
diagrams/             erd_source.md, erd_reporting_layer.md, refresh_flow.md (render on GitHub)
sql/00_profiling/     the query behind every finding (P01 to P21, and P22 in its own file)
sql/01_before/        Q1 to Q4 on the clinical schema as it is
sql/02_layer/         reporting schema DDL (star schema)
sql/03_load/          one-time provider history back-fill; the nightly refresh
sql/04_after/         Q1 to Q4 on the reporting layer
sql/05_index_only/    the "just add indexes" alternative, on a throwaway copy
sql/06_improvement/   refresh health check and a failure demo
sql/07_change_request/ a new question answered with no schema change (LO4)
sql/tests/            13 correctness checks, run-twice fingerprint, race-condition demo
measurements/         every timing run (results.csv), query plans, profiling, test output, answers/
measure.ps1, run_before.ps1, run_after.ps1, run_index_only.ps1, save_answers.ps1   timing harness
docker-compose.yml, .env.example, scale_up.py, schema.sql, load.sql, data/   environment and clinical extract
```

## How to run everything (Windows PowerShell)

The `docker compose` and `psql` lines work the same on Linux or macOS; the `.ps1` timing scripts are PowerShell.

```powershell
# 1. Server (1 CPU, 1 GB, shared_buffers=128MB): set your own password in .env
copy .env.example .env
docker compose up -d
docker compose ps                     # wait for (healthy)

# 2. Clinical extract: sample, then x4 (default) and x12 (3x default) in their own databases
docker compose exec db psql -U healthtech -d healthtech -v ON_ERROR_STOP=1 -f schema.sql
docker compose exec db psql -U healthtech -d healthtech -v ON_ERROR_STOP=1 -f load.sql
pip install pandas
python scale_up.py                    # -> scaled/x4
python scale_up.py --factor 12        # -> scaled/x12
docker compose exec db createdb -U healthtech healthtech_x4
docker compose exec -w /lab/scaled/x4 db psql -U healthtech -d healthtech_x4 -v ON_ERROR_STOP=1 -f /lab/schema.sql
docker compose exec -w /lab/scaled/x4 db psql -U healthtech -d healthtech_x4 -v ON_ERROR_STOP=1 -f /lab/load.sql
#    (repeat the last three lines with x12)

# 3. Before timings and profiling
.\run_before.ps1
docker compose exec -T db psql -U healthtech -d healthtech_x4 -X -f /lab/sql/00_profiling/profile_checks.sql
docker compose exec -T db psql -U healthtech -d healthtech -X -f /lab/sql/00_profiling/p22_procedure_provider.sql

# 4. Build the reporting layer (per database)
docker compose exec -T db psql -U healthtech -d healthtech_x4 -X -q -f /lab/sql/02_layer/01_reporting_schema.sql
docker compose exec -T db psql -U healthtech -d healthtech_x4 -X -f /lab/sql/03_load/01_backfill_provider_history.sql
docker compose exec -T db psql -U healthtech -d healthtech_x4 -X -q -f /lab/sql/03_load/02_refresh.sql
docker compose exec -T db psql -U healthtech -d healthtech_x4 -X -f /lab/sql/06_improvement/01_refresh_health.sql

# 5. After timings, checks, alternative
.\run_after.ps1
docker compose exec -T db psql -U healthtech -d healthtech_x4 -X -f /lab/sql/tests/01_layer_checks.sql
.\run_index_only.ps1                  # after sql/05_index_only/00_setup_index_only_copy.sql
.\save_answers.ps1                    # needs the layer built on healthtech (sample) too
```

PowerShell blocks scripts by default; run `Set-ExecutionPolicy -Scope Process Bypass` once per terminal. The password lives only in `.env`, which git ignores.

## Notes

- `scale_up.py` was written for this engagement because it was not supplied with the extract; how it grows the data, and the one side effect (readmission rates rise with size), is explained at the top of the script and in the measurement report.
- The default factor is 4 (138,688 sample visits become 554,752, the brief's "about half a million"); three times the default is 12.