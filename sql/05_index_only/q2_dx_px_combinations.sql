-- Q2 (before): What conditions and treatments go together?
-- Diagnosis-and-procedure pairs recorded on the same encounter, network-wide.
-- Counted as distinct encounters, because joining diagnoses to procedures
-- multiplies rows (2 diagnoses x 3 procedures = 6 rows for one encounter).
SELECT d.icd10_code,
       p.cpt_code,
       count(DISTINCT d.encounter_id) AS encounters_with_both
FROM index_only.diagnoses d
JOIN index_only.procedures p ON p.encounter_id = d.encounter_id
GROUP BY d.icd10_code, p.cpt_code
ORDER BY encounters_with_both DESC, d.icd10_code, p.cpt_code;
