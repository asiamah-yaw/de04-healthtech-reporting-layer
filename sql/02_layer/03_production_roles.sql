-- 03_production_roles.sql - the separation ADR-006 promises, enforced by the database.
-- FOR THE PRODUCTION SERVER, not the lab: in the lab one user owns everything.
-- Run once, as the database owner, after 01_reporting_schema.sql.
--
--   reporting_loader : the nightly refresh. Can READ clinical, can write ONLY reporting.
--   reporting_reader : analysts and dashboards. Can read ONLY reporting.
-- Nobody here can insert, change or delete anything in clinical.
-- Both are group roles (NOLOGIN); the DBA grants them to the real login accounts, e.g.
--   GRANT reporting_loader TO refresh_job;   GRANT reporting_reader TO analyst_alice;
-- Tested on a throwaway server: the full nightly refresh ran as a member of
-- reporting_loader and succeeded; the only messages were two warnings that it may not
-- ANALYZE tables it does not own (PostgreSQL 16 keeps that to the owner), which the
-- database's automatic statistics job covers.
-- Checked by sql/tests/05_production_roles_check.sql, which runs this inside a
-- transaction and rolls it back, so nothing is left behind.

CREATE ROLE reporting_loader NOLOGIN;
CREATE ROLE reporting_reader NOLOGIN;

-- loader: read-only on clinical
GRANT USAGE  ON SCHEMA clinical TO reporting_loader;
GRANT SELECT ON ALL TABLES IN SCHEMA clinical TO reporting_loader;

-- loader: read and write on reporting (the refresh deletes and reloads, and logs its runs)
GRANT USAGE ON SCHEMA reporting TO reporting_loader;
GRANT SELECT, INSERT, UPDATE, DELETE ON ALL TABLES IN SCHEMA reporting TO reporting_loader;
GRANT USAGE, SELECT, UPDATE ON ALL SEQUENCES IN SCHEMA reporting TO reporting_loader;

-- reader: reporting only, read only
GRANT USAGE  ON SCHEMA reporting TO reporting_reader;
GRANT SELECT ON ALL TABLES IN SCHEMA reporting TO reporting_reader;   -- includes the refresh_health view
