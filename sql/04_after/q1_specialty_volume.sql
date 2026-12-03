-- Q1 (after): How busy is each specialty, month by month?
-- Reads the pre-computed summary (one row per specialty x month x visit type).
-- distinct_patients is exact at this grain; do not add it up across months or visit
-- types (the same patient would be counted more than once).
SELECT s.specialty_name, a.month_start AS month, a.visit_type,
       a.encounters, a.distinct_patients
FROM reporting.agg_specialty_month a
JOIN reporting.dim_specialty s USING (specialty_sk)
ORDER BY s.specialty_name, a.month_start, a.visit_type;