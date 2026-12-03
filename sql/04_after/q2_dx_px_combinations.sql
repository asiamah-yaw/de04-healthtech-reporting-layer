-- Q2 (after): What conditions and treatments go together?
-- Reads the pre-computed pair counts. Diagnosis codes are standardised, so each real
-- combination appears once (300 combinations, not 555). "Together" means recorded on
-- the same encounter; the data does not say which procedure treated which diagnosis.
SELECT d.icd10_code, d.icd10_description, p.cpt_code, p.cpt_description,
       a.encounters_with_both
FROM reporting.agg_dx_px_combination a
JOIN reporting.dim_diagnosis d USING (diagnosis_sk)
JOIN reporting.dim_procedure p USING (procedure_sk)
ORDER BY a.encounters_with_both DESC, d.icd10_code, p.cpt_code;