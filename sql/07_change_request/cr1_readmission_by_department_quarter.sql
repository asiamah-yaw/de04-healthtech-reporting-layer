-- CR-1 (change request, after the design was built):
--   "Which DEPARTMENTS readmit most, quarter by quarter, counting each visit in the
--    department it actually happened in at the time, and how sure are we of that?"
--
-- Not one of the original four questions, and nothing was built for it. It is answered
-- from the existing star with NO new tables and NO change to the load: fact_encounter
-- already holds the readmission flags (ADR-003), the department as recorded or inferred
-- from provider history (ADR-004), and the date key. This is what choosing the finest
-- grain (one row per visit, ADR-001) buys.
--
-- Adjusted rule (inpatient discharges; deaths, planned returns, transfers and the last
-- 30 days excluded). share_inferred_pct shows how much of each figure rests on department
-- history from before the July 2025 upgrade (low confidence).
SELECT dd.department_name,
       dd.hospital_name,
       d.year,
       d.quarter,
       count(*)                                     AS adjusted_discharges,
       count(*) FILTER (WHERE f.readmitted_adjusted) AS adjusted_readmissions,
       round(100.0 * count(*) FILTER (WHERE f.readmitted_adjusted) / count(*), 2) AS adjusted_rate_pct,
       round(100.0 * count(*) FILTER (WHERE f.department_source = 'inferred') / count(*), 1) AS share_inferred_pct
FROM reporting.fact_encounter f
JOIN reporting.dim_department dd ON dd.department_sk = f.department_sk
JOIN reporting.dim_date d        ON d.date_key       = f.discharge_date_key
WHERE f.counts_in_adjusted_rate          -- only discharges that count under the adjusted rule
GROUP BY dd.department_name, dd.hospital_name, d.year, d.quarter
ORDER BY d.year, d.quarter, adjusted_rate_pct DESC, dd.department_name;