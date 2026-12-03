-- 01_layer_checks.sql - is the reporting layer correct, and is the clinical schema untouched?
-- Every check prints PASS or FAIL with the numbers it compared, so a reviewer can re-run it.
-- Run after a refresh:  psql -d healthtech_x4 -f sql/tests/01_layer_checks.sql

\pset footer off
SET search_path TO reporting;

WITH dup AS (            -- exact duplicate bill lines (finding F-04)
    SELECT count(*) AS n, coalesce(sum(charge_amount), 0) AS value
    FROM (SELECT charge_amount, row_number() OVER (PARTITION BY encounter_id, charge_amount, billed_at
                                                  ORDER BY billing_id) AS copy_no
          FROM clinical.billing) x
    WHERE copy_no > 1
), checks AS (
    SELECT 'T01 every clinical encounter is in fact_encounter' AS test,
           (SELECT count(*) FROM clinical.encounters)::numeric AS expected,
           (SELECT count(*) FROM fact_encounter)::numeric      AS actual
    UNION ALL
    SELECT 'T02 fact_billing = clinical bills minus exact duplicates',
           (SELECT count(*) FROM clinical.billing) - (SELECT n FROM dup),
           (SELECT count(*) FROM fact_billing)
    UNION ALL
    SELECT 'T03 layer revenue = clinical revenue minus duplicate value',
           (SELECT sum(charge_amount) FROM clinical.billing) - (SELECT value FROM dup),
           (SELECT sum(revenue) FROM agg_revenue_month)
    UNION ALL
    SELECT 'T04 Q1 summary encounters add up to fact_encounter',
           (SELECT count(*) FROM fact_encounter),
           (SELECT sum(encounters) FROM agg_specialty_month)
    UNION ALL
    -- T05 standardises codes with the same rule the refresh uses (02_refresh.sql, step 3,
    -- dim_diagnosis): upper(replace(icd10_code, '.', '')), so E11.9 and E119 both become E119.
    SELECT 'T05 Q2 pair counts match a direct count from clinical (codes standardised)',
           (SELECT count(*) FROM (SELECT DISTINCT d.encounter_id, upper(replace(d.icd10_code, '.', '')), p.cpt_code
                                  FROM clinical.diagnoses d JOIN clinical.procedures p USING (encounter_id)) x),
           (SELECT sum(encounters_with_both) FROM agg_dx_px_combination)
    UNION ALL
    SELECT 'T06 Q3 summary readmissions add up to fact_encounter flags',
           (SELECT count(*) FROM fact_encounter WHERE readmitted_30d),
           (SELECT sum(readmissions) FROM agg_readmission_month)
    UNION ALL
    SELECT 'T07 Q3 discharges = clinical encounters with a discharge date',
           (SELECT count(*) FROM clinical.encounters WHERE discharge_date IS NOT NULL),
           (SELECT sum(discharges) FROM agg_readmission_month)
    UNION ALL
    SELECT 'T08 provider history: no two versions of a provider overlap',
           0,
           (SELECT count(*) FROM dim_provider a JOIN dim_provider b
              ON a.provider_id = b.provider_id AND a.provider_sk < b.provider_sk
             AND a.valid_from <= b.valid_to AND b.valid_from <= a.valid_to)
    UNION ALL
    SELECT 'T09 provider history: every clinical provider has exactly one current version',
           (SELECT count(*) FROM clinical.providers),
           (SELECT count(*) FROM dim_provider WHERE is_current AND provider_sk <> 0)
    UNION ALL
    SELECT 'T10 visits with "Unknown provider" = visits whose provider does not exist',
           (SELECT count(*) FROM clinical.encounters e WHERE NOT EXISTS
                (SELECT 1 FROM clinical.providers p WHERE p.provider_id = e.provider_id)),
           (SELECT count(*) FROM fact_encounter WHERE provider_sk = 0)
    UNION ALL
    SELECT 'T11 clinical schema untouched: only its 8 primary-key indexes exist',
           8,
           -- 8 indexes in all, and every one a primary key (otherwise -1): a dropped primary
           -- key plus an added index cannot pass
           (SELECT CASE WHEN count(*) = count(*) FILTER (WHERE i.indisprimary) THEN count(*) ELSE -1 END
              FROM pg_index i JOIN pg_class c ON c.oid = i.indrelid
             WHERE c.relnamespace = 'clinical'::regnamespace)
    UNION ALL
    SELECT 'T12 clinical schema untouched: still 8 tables, no foreign keys, no triggers',
           8,
           (SELECT count(*) FROM pg_tables WHERE schemaname = 'clinical')
         + (SELECT count(*) FROM information_schema.table_constraints
             WHERE table_schema = 'clinical' AND constraint_type = 'FOREIGN KEY')
         + (SELECT count(*) FROM information_schema.triggers WHERE trigger_schema = 'clinical')
    UNION ALL
    SELECT 'T13 last refresh succeeded',
           1,
           (SELECT (status = 'succeeded')::int FROM refresh_log
             WHERE status <> 'skipped_already_running' ORDER BY run_id DESC LIMIT 1)
)
SELECT CASE WHEN expected = actual THEN 'PASS' ELSE 'FAIL' END AS result, test, expected, actual
FROM checks;