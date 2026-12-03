-- 02_add_refresh_snapshot_columns.sql - upgrade an existing reporting layer in place.
-- Adds the four columns where each refresh records what the clinical system held,
-- so the health check no longer reads the clinical tables during the day.
-- Safe to run more than once (IF NOT EXISTS); changes nothing else, drops nothing.
-- A new install does not need it: 01_reporting_schema.sql already has these columns.
-- Run:  psql -d healthtech_x4 -v ON_ERROR_STOP=1 -f sql/02_layer/02_add_refresh_snapshot_columns.sql
ALTER TABLE reporting.refresh_log
    ADD COLUMN IF NOT EXISTS src_visits       bigint,
    ADD COLUMN IF NOT EXISTS src_bills        bigint,
    ADD COLUMN IF NOT EXISTS src_revenue      numeric,
    ADD COLUMN IF NOT EXISTS src_latest_visit date;
