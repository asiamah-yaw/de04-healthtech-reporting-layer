-- Q1 (before): How busy is each specialty, month by month?
-- Encounters and distinct patients per specialty, per month, per visit type,
-- answered directly against the clinical schema as it is.
-- Specialty taken from encounters.specialty_id (the copy stored on each encounter).
SELECT s.specialty_name,
       date_trunc('month', e.admission_date)::date AS month,
       e.visit_type,
       count(*)                     AS encounters,
       count(DISTINCT e.patient_id) AS distinct_patients
FROM index_only.encounters e
JOIN index_only.specialties s ON s.specialty_id = e.specialty_id
GROUP BY s.specialty_name, date_trunc('month', e.admission_date), e.visit_type
ORDER BY s.specialty_name, month, e.visit_type;
