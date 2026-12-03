-- ADR-003 alternative A, measured: Q1 answered from the fact table, without the summary table.
SELECT s.specialty_name, d.month_start AS month, f.visit_type,
       count(*) AS encounters, count(DISTINCT f.patient_sk) AS distinct_patients
FROM reporting.fact_encounter f
JOIN reporting.dim_date d      ON d.date_key = f.admission_date_key
JOIN reporting.dim_specialty s ON s.specialty_sk = f.specialty_sk
GROUP BY s.specialty_name, d.month_start, f.visit_type
ORDER BY s.specialty_name, d.month_start, f.visit_type;
