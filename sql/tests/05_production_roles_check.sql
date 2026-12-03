-- 05_production_roles_check.sql - checks sql/02_layer/03_production_roles.sql without
-- leaving anything behind: creates the roles inside a transaction, asks the database what
-- each role is allowed to do, then rolls everything back.
-- Run:  psql -d healthtech -f sql/tests/05_production_roles_check.sql
\set ON_ERROR_STOP on
BEGIN;
\ir ../02_layer/03_production_roles.sql

SELECT CASE WHEN actual = expected THEN 'PASS' ELSE 'FAIL' END AS result, check_name, expected, actual
FROM (VALUES
  ('R0 both roles exist',                           true,  (SELECT count(*) = 2 FROM pg_roles
                                                             WHERE rolname IN ('reporting_loader', 'reporting_reader'))),
  ('R1 loader can read clinical visits',            true,  has_table_privilege('reporting_loader', 'clinical.encounters', 'SELECT')),
  ('R2 loader cannot add clinical visits',          false, has_table_privilege('reporting_loader', 'clinical.encounters', 'INSERT')),
  ('R3 loader cannot change clinical bills',        false, has_table_privilege('reporting_loader', 'clinical.billing', 'UPDATE')),
  ('R4 loader cannot delete clinical diagnoses',    false, has_table_privilege('reporting_loader', 'clinical.diagnoses', 'DELETE')),
  ('R5 loader can reload the reporting fact table', true,  has_table_privilege('reporting_loader', 'reporting.fact_encounter', 'DELETE')
                                                       AND has_table_privilege('reporting_loader', 'reporting.fact_encounter', 'INSERT')),
  ('R6 reader can read the reports',                true,  has_table_privilege('reporting_reader', 'reporting.agg_revenue_month', 'SELECT')),
  ('R7 reader can read the health check',           true,  has_table_privilege('reporting_reader', 'reporting.refresh_health', 'SELECT')),
  ('R8 reader cannot read clinical data',           false, has_table_privilege('reporting_reader', 'clinical.patients', 'SELECT')),
  ('R9 reader cannot change the reports',           false, has_table_privilege('reporting_reader', 'reporting.agg_revenue_month', 'UPDATE'))
) AS t(check_name, expected, actual);

ROLLBACK;
SELECT count(*) AS roles_left_behind FROM pg_roles WHERE rolname IN ('reporting_loader', 'reporting_reader');
