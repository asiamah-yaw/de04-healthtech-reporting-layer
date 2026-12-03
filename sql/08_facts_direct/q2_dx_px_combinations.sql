-- ADR-003 alternative A, measured: Q2 answered from the two bridges, without the summary table.
SELECT d.icd10_code, d.icd10_description, p.cpt_code, p.cpt_description,
       count(*) AS encounters_with_both
FROM reporting.bridge_encounter_diagnosis bd
JOIN reporting.bridge_encounter_procedure bp USING (encounter_id)
JOIN reporting.dim_diagnosis d ON d.diagnosis_sk = bd.diagnosis_sk
JOIN reporting.dim_procedure p ON p.procedure_sk = bp.procedure_sk
GROUP BY d.icd10_code, d.icd10_description, p.cpt_code, p.cpt_description
ORDER BY encounters_with_both DESC, d.icd10_code, p.cpt_code;
