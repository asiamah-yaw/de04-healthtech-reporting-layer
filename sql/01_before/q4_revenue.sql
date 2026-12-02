-- Q4 (before): Where does the money come from?
-- Revenue (charge_amount) by specialty by month, from billing.
-- Billing has no specialty, so it is joined through its encounter.
-- Month = the month the bill was raised (billed_at).
SELECT s.specialty_name,
       date_trunc('month', b.billed_at)::date AS month,
       sum(b.charge_amount)                   AS revenue
FROM clinical.billing b
JOIN clinical.encounters  e ON e.encounter_id = b.encounter_id
JOIN clinical.specialties s ON s.specialty_id = e.specialty_id
GROUP BY s.specialty_name, date_trunc('month', b.billed_at)
ORDER BY s.specialty_name, month;