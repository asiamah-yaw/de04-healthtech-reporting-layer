-- 02_fingerprint.sql - one line that summarises the whole reporting layer.
-- Run it, refresh, run it again: if the refresh is idempotent (safe to run twice),
-- the counts and the fingerprint are identical.
-- The fingerprint is an md5 hash of every row of the four answer tables and of the
-- provider history: change one number anywhere and the hash changes completely.
-- It is only ever compared within one test run (before and after a refresh), where the
-- tables' column order and the boundaries between the five parts cannot change, so
-- joining the parts without a separator is safe for that purpose. Left as it is so the
-- fingerprints saved in measurements/ stay reproducible.
SET search_path TO reporting;
SELECT (SELECT count(*) FROM fact_encounter) AS encounters,
       (SELECT count(*) FROM fact_billing)   AS bills,
       (SELECT sum(revenue) FROM agg_revenue_month) AS revenue,
       (SELECT sum(readmissions) FROM agg_readmission_month) AS readmissions,
       (SELECT count(*) FROM dim_provider) AS provider_versions,
       md5(
         (SELECT string_agg(t::text, ',' ORDER BY t::text) FROM agg_specialty_month t) ||
         (SELECT string_agg(t::text, ',' ORDER BY t::text) FROM agg_dx_px_combination t) ||
         (SELECT string_agg(t::text, ',' ORDER BY t::text) FROM agg_readmission_month t) ||
         (SELECT string_agg(t::text, ',' ORDER BY t::text) FROM agg_revenue_month t) ||
         (SELECT string_agg(concat_ws('|', provider_id, department_sk, valid_from, valid_to, is_current), ','
                            ORDER BY provider_id, valid_from) FROM dim_provider)
       ) AS fingerprint;