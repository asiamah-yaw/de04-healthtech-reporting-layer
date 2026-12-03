-- 00_setup_index_only_copy.sql - the "just add indexes" alternative, tested fairly.
-- Half the team wants to add indexes to the clinical database. We may not touch it,
-- so we copy the tables the four questions use into a throwaway schema, add the
-- indexes that camp would add, and time the SAME four before-queries against it.
-- Nothing in "clinical" changes. Drop the copy afterwards with:
--   DROP SCHEMA index_only CASCADE;

\set ON_ERROR_STOP on
\timing on
DROP SCHEMA IF EXISTS index_only CASCADE;
CREATE SCHEMA index_only;

CREATE TABLE index_only.encounters  AS SELECT * FROM clinical.encounters;
CREATE TABLE index_only.diagnoses   AS SELECT * FROM clinical.diagnoses;
CREATE TABLE index_only.procedures  AS SELECT * FROM clinical.procedures;
CREATE TABLE index_only.billing     AS SELECT * FROM clinical.billing;
CREATE TABLE index_only.specialties AS SELECT * FROM clinical.specialties;

-- The indexes the "add indexes" camp would add: one per join or filter column.
CREATE INDEX ON index_only.encounters (patient_id, admission_date);   -- Q3 readmission search
CREATE INDEX ON index_only.encounters (specialty_id);
CREATE INDEX ON index_only.diagnoses  (encounter_id);                 -- Q2 join
CREATE INDEX ON index_only.procedures (encounter_id);                 -- Q2 join
CREATE INDEX ON index_only.billing    (encounter_id);                 -- Q4 join
ALTER TABLE index_only.encounters ADD PRIMARY KEY (encounter_id);
ANALYZE index_only.encounters, index_only.diagnoses, index_only.procedures, index_only.billing;

-- What the indexes cost in space (they would sit on the clinical system)
SELECT pg_size_pretty(sum(pg_relation_size(indexrelid))) AS index_space
FROM pg_index i JOIN pg_class c ON c.oid = i.indrelid
JOIN pg_namespace n ON n.oid = c.relnamespace
WHERE n.nspname = 'index_only';