-- ADR-003 alternative A, measured: Q4 answered from fact_billing, without the summary table.
SELECT s.specialty_name, d.month_start AS month, sum(b.charge_amount) AS revenue, count(*) AS bills
FROM reporting.fact_billing b
JOIN reporting.dim_date d      ON d.date_key = b.billed_date_key
JOIN reporting.dim_specialty s ON s.specialty_sk = b.specialty_sk
GROUP BY s.specialty_name, d.month_start
ORDER BY s.specialty_name, d.month_start;
