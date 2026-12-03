-- ADR-003 alternative A, measured: Q3 answered from the fact table, without the summary table.
-- (The per-visit readmission flags are still worked out by the refresh.)
SELECT s.specialty_name,
       count(*) AS discharges,
       count(*) FILTER (WHERE f.readmitted_30d) AS readmissions,
       round(100.0 * count(*) FILTER (WHERE f.readmitted_30d) / count(*), 2) AS literal_rate_pct,
       count(*) FILTER (WHERE f.counts_in_adjusted_rate) AS adjusted_discharges,
       count(*) FILTER (WHERE f.readmitted_adjusted)     AS adjusted_readmissions,
       round(100.0 * count(*) FILTER (WHERE f.readmitted_adjusted)
             / nullif(count(*) FILTER (WHERE f.counts_in_adjusted_rate), 0), 2) AS adjusted_rate_pct
FROM reporting.fact_encounter f
JOIN reporting.dim_specialty s ON s.specialty_sk = f.specialty_sk
WHERE f.discharge_date_key IS NOT NULL
GROUP BY s.specialty_name
ORDER BY literal_rate_pct DESC, s.specialty_name;
