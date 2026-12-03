-- 04_clinical_fingerprint.sql - one line per clinical table: its row count and an md5 hash
-- of every row, in key order. Run it before and after a refresh: if the eight lines are
-- identical, the refresh changed no clinical data at all (tests T11 and T12 only check the
-- clinical tables' structure). Read-only.
-- The hash uses each row as text (t::text), which follows the table's column order. It is
-- only ever compared within one test run, where the column order cannot change, so a
-- difference always means the data changed.
SELECT * FROM (
          SELECT 'encounters',  count(*), md5(string_agg(t::text, '|' ORDER BY encounter_id))  FROM clinical.encounters  t
UNION ALL SELECT 'billing',     count(*), md5(string_agg(t::text, '|' ORDER BY billing_id))    FROM clinical.billing     t
UNION ALL SELECT 'diagnoses',   count(*), md5(string_agg(t::text, '|' ORDER BY diagnosis_id))  FROM clinical.diagnoses   t
UNION ALL SELECT 'procedures',  count(*), md5(string_agg(t::text, '|' ORDER BY procedure_id))  FROM clinical.procedures  t
UNION ALL SELECT 'patients',    count(*), md5(string_agg(t::text, '|' ORDER BY patient_id))    FROM clinical.patients    t
UNION ALL SELECT 'providers',   count(*), md5(string_agg(t::text, '|' ORDER BY provider_id))   FROM clinical.providers   t
UNION ALL SELECT 'departments', count(*), md5(string_agg(t::text, '|' ORDER BY department_id)) FROM clinical.departments t
UNION ALL SELECT 'specialties', count(*), md5(string_agg(t::text, '|' ORDER BY specialty_id))  FROM clinical.specialties t
) AS t(clinical_table, rows, fingerprint)
ORDER BY clinical_table;
