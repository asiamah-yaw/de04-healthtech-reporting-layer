-- p22_procedure_provider.sql - one extra profiling check, kept in its own file so the
-- saved outputs of P01 to P21 (sample, x4, x12) stay exactly as they were run.
-- Read-only: a single SELECT. Nothing in the clinical schema is changed.
-- Question: how often is a procedure recorded against a different provider from the
-- one on its visit, and are those providers real? (Finding: "looked wrong, is not wrong".)
-- Run:  psql -d healthtech -f sql/00_profiling/p22_procedure_provider.sql

\pset footer off
SET search_path TO clinical;

\echo '== P22 Procedures performed by a provider other than the visit''s provider'
SELECT count(*)                                                   AS procedures_on_known_visits,
       count(*) FILTER (WHERE p.provider_id <> e.provider_id)     AS by_other_provider,
       round(100.0 * count(*) FILTER (WHERE p.provider_id <> e.provider_id) / count(*), 2) AS pct_by_other_provider,
       count(*) FILTER (WHERE p.provider_id <> e.provider_id
                          AND EXISTS (SELECT 1 FROM providers pr WHERE pr.provider_id = p.provider_id))
                                                                   AS other_provider_exists
FROM procedures p
JOIN encounters e USING (encounter_id);