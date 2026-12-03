-- Q3 (after): Which specialties keep readmitting patients?
-- Rates are worked out from counts, which add up across months, so any period works.
-- Two versions side by side:
--   literal  = the brief's rule (any discharge, any next visit 0-30 days later)
--   adjusted = inpatient discharges only; excludes deaths, planned returns, transfers,
--              and the last 30 days of data; next INPATIENT admission 1-30 days later.
-- The choice of rule is Dr Mensah's (see data_findings.md, F-01).
SELECT s.specialty_name,
       sum(a.discharges)   AS discharges,
       sum(a.readmissions) AS readmissions,
       round(100.0 * sum(a.readmissions) / nullif(sum(a.discharges), 0), 2) AS literal_rate_pct,
       sum(a.adjusted_discharges)   AS adjusted_discharges,
       sum(a.adjusted_readmissions) AS adjusted_readmissions,
       round(100.0 * sum(a.adjusted_readmissions) / nullif(sum(a.adjusted_discharges), 0), 2) AS adjusted_rate_pct
FROM reporting.agg_readmission_month a
JOIN reporting.dim_specialty s USING (specialty_sk)
GROUP BY s.specialty_name
ORDER BY literal_rate_pct DESC;