-- Q3 (before): Which specialties keep readmitting patients?
-- The brief's definition, taken literally: a discharge followed by a new
-- encounter for the same patient within 30 days.
-- For every discharged encounter, look for any other encounter of the same
-- patient admitted 0 to 30 days after that discharge (checked once per discharge).
SELECT specialty_name,
       count(*)                                              AS discharges,
       count(*) FILTER (WHERE readmitted)                    AS readmissions,
       round(100.0 * count(*) FILTER (WHERE readmitted) / count(*), 2) AS readmission_rate_pct
FROM (
    SELECT s.specialty_name,
           EXISTS (
               SELECT 1
               FROM index_only.encounters nxt
               WHERE nxt.patient_id     = e.patient_id
                 AND nxt.encounter_id  <> e.encounter_id
                 AND nxt.admission_date >= e.discharge_date
                 AND nxt.admission_date <= e.discharge_date + 30
           ) AS readmitted
    FROM index_only.encounters e
    JOIN index_only.specialties s ON s.specialty_id = e.specialty_id
    WHERE e.discharge_date IS NOT NULL
) per_discharge
GROUP BY specialty_name
ORDER BY readmission_rate_pct DESC;
