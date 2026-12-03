-- Q3 (before), written well: the same literal rule as q3_readmission_rate.sql,
-- on the clinical schema as it is (no indexes added), but in one pass over the visits.
--
-- Why q3_readmission_rate.sql never finishes: for every discharge it searches the whole
-- visits table again (about 300 billion comparisons at x4). This version instead puts
-- every admission and every discharge into one list per patient, sorted by date, and
-- for each discharge counts the admissions in the next 30 days with a window function.
-- One sort instead of one search per discharge.
--
-- Same rule: a discharge counts as readmitted if ANOTHER visit of the same patient was
-- admitted 0 to 30 days after it. The visit's own admission is taken off the count.
-- Specialty: the copy stored on the visit, as in the other before-queries (F-06).
WITH events AS (
    SELECT patient_id, encounter_id, specialty_id, admission_date, discharge_date,
           discharge_date AS d, 'D' AS kind
    FROM clinical.encounters WHERE discharge_date IS NOT NULL
    UNION ALL
    SELECT patient_id, encounter_id, specialty_id, admission_date, discharge_date,
           admission_date AS d, 'A' AS kind
    FROM clinical.encounters
), counted AS (
    SELECT e.*,
           count(*) FILTER (WHERE kind = 'A') OVER (
               PARTITION BY patient_id ORDER BY d
               RANGE BETWEEN CURRENT ROW AND INTERVAL '30 days' FOLLOWING) AS admissions_next_30d
    FROM events e
), per_discharge AS (
    SELECT specialty_id,
           admissions_next_30d
             - CASE WHEN admission_date BETWEEN discharge_date AND discharge_date + 30 THEN 1 ELSE 0 END
             > 0 AS readmitted
    FROM counted
    WHERE kind = 'D'
)
SELECT s.specialty_name,
       count(*)                                              AS discharges,
       count(*) FILTER (WHERE readmitted)                    AS readmissions,
       round(100.0 * count(*) FILTER (WHERE readmitted) / count(*), 2) AS readmission_rate_pct
FROM per_discharge p
JOIN clinical.specialties s ON s.specialty_id = p.specialty_id
GROUP BY s.specialty_name
ORDER BY readmission_rate_pct DESC;
