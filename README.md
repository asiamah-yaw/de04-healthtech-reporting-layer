# HealthTech Analytics: clinical extract and lab server

One PostgreSQL 16 server on deliberately small hardware (1 CPU, 1 GB memory,
`shared_buffers=128MB`, other settings default), with the clinical extract loaded
into the `clinical` schema.

## Folder layout

```
docker-compose.yml   the server
.env.example         copy to .env and set your password (.env is git-ignored)
schema.sql           the clinical schema, as extracted (do not change)
load.sql             loads data/*.csv into the clinical schema (do not change)
scale_up.py          grows the sample to the sizes used for timing
data/                the sample CSVs
scaled/x4/data/      default scale (created by scale_up.py, git-ignored)
scaled/x12/data/     3x the default (created by scale_up.py, git-ignored)
```

## 1. Start the server

```bash
cp .env.example .env            # Windows PowerShell: copy .env.example .env
# edit .env and set POSTGRES_PASSWORD
docker compose up -d
docker compose ps               # wait until db shows "healthy"
```

## 2. Load the sample (database `healthtech`)

```bash
docker compose exec db psql -U healthtech -d healthtech -v ON_ERROR_STOP=1 -f schema.sql
docker compose exec db psql -U healthtech -d healthtech -v ON_ERROR_STOP=1 -f load.sql
```

`load.sql` ends by printing a row count for each of the eight tables. Record them.

## 3. Make the scaled data

Needs Python 3.9+ and pandas (`pip install pandas`).

```bash
python scale_up.py              # default factor 4  -> scaled/x4
python scale_up.py --factor 12  # 3x the default    -> scaled/x12
```

How the script grows the data, and why, is explained at the top of `scale_up.py`.
In short: patients, providers, departments and specialties stay the same size;
encounters and their diagnoses, procedures and bills are copied, with every data
problem kept in the same proportion.

## 4. Load each scale into its own database

Each scale lives in its own database, so switching scale never needs a reload.

```bash
docker compose exec db createdb -U healthtech healthtech_x4
docker compose exec -w /lab/scaled/x4 db psql -U healthtech -d healthtech_x4 -v ON_ERROR_STOP=1 -f /lab/schema.sql
docker compose exec -w /lab/scaled/x4 db psql -U healthtech -d healthtech_x4 -v ON_ERROR_STOP=1 -f /lab/load.sql

docker compose exec db createdb -U healthtech healthtech_x12
docker compose exec -w /lab/scaled/x12 db psql -U healthtech -d healthtech_x12 -v ON_ERROR_STOP=1 -f /lab/schema.sql
docker compose exec -w /lab/scaled/x12 db psql -U healthtech -d healthtech_x12 -v ON_ERROR_STOP=1 -f /lab/load.sql
```

`-w` sets the folder psql runs from, which is what lets `load.sql` find `data/`
without being edited.

## 5. Open a psql session

```bash
docker compose exec db psql -U healthtech -d healthtech_x4
```

Check the version you are measuring on, and record it with your timings:

```sql
SELECT version();
SHOW shared_buffers;
```

## Stopping and starting

```bash
docker compose stop     # keeps the data
docker compose start
docker compose down -v  # deletes the databases as well; you would have to reload
```
