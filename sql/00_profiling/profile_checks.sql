-- profile_checks.sql - Phase 2: find and COUNT the data problems in the clinical extract.
-- Read-only: every statement is a SELECT. Nothing in the clinical schema is changed.
-- Each check is labelled P01, P02, ... and the findings memo refers to these labels,
-- so a reviewer can re-run the exact query behind each finding.
-- Run:  psql -d healthtech_x4 -f sql/00_profiling/profile_checks.sql

\pset footer off
SET search_path TO clinical;

\echo '== P01 Row counts and data window'
SELECT (SELECT count(*) FROM encounters) AS encounters,
       (SELECT count(*) FROM patients)   AS patients,
       (SELECT count(*) FROM providers)  AS providers,
       (SELECT count(*) FROM billing)    AS billing_rows,
       (SELECT min(admission_date) FROM encounters) AS first_admission,
       (SELECT max(admission_date) FROM encounters) AS last_admission;

\echo '== P02 Orphan references (no foreign keys, so nothing stops these)'
SELECT 'encounter -> missing patient'  AS check_name, count(*) AS rows FROM encounters e WHERE NOT EXISTS (SELECT 1 FROM patients p  WHERE p.patient_id  = e.patient_id)
UNION ALL SELECT 'encounter -> missing provider',   count(*) FROM encounters e WHERE NOT EXISTS (SELECT 1 FROM providers p WHERE p.provider_id = e.provider_id)
UNION ALL SELECT 'encounter -> missing specialty',  count(*) FROM encounters e WHERE NOT EXISTS (SELECT 1 FROM specialties s WHERE s.specialty_id = e.specialty_id)
UNION ALL SELECT 'diagnosis -> missing encounter',  count(*) FROM diagnoses d  WHERE NOT EXISTS (SELECT 1 FROM encounters e WHERE e.encounter_id = d.encounter_id)
UNION ALL SELECT 'procedure -> missing encounter',  count(*) FROM procedures p WHERE NOT EXISTS (SELECT 1 FROM encounters e WHERE e.encounter_id = p.encounter_id)
UNION ALL SELECT 'bill -> missing encounter',       count(*) FROM billing b    WHERE NOT EXISTS (SELECT 1 FROM encounters e WHERE e.encounter_id = b.encounter_id)
UNION ALL SELECT 'provider -> missing department',  count(*) FROM providers p  WHERE NOT EXISTS (SELECT 1 FROM departments d WHERE d.department_id = p.department_id)
UNION ALL SELECT 'provider -> missing specialty',   count(*) FROM providers p  WHERE NOT EXISTS (SELECT 1 FROM specialties s WHERE s.specialty_id = p.specialty_id);

\echo '== P03 Revenue lost when bills cannot reach a specialty (orphan bills)'
SELECT count(*) AS orphan_bills, sum(charge_amount) AS orphan_charge,
       round(100.0 * sum(charge_amount) / (SELECT sum(charge_amount) FROM billing), 3) AS pct_of_all_charges
FROM billing b WHERE NOT EXISTS (SELECT 1 FROM encounters e WHERE e.encounter_id = b.encounter_id);

\echo '== P04 encounters.department_id by month (system upgrade boundary)'
SELECT date_trunc('month', admission_date)::date AS month, count(*) AS encounters,
       count(department_id) AS with_department,
       round(100.0 * count(department_id) / count(*), 1) AS pct_filled
FROM encounters GROUP BY 1 ORDER BY 1;

\echo '== P05 Specialty stored twice: encounter copy vs provider record'
SELECT count(*) AS encounters_with_known_provider,
       count(*) FILTER (WHERE e.specialty_id IS DISTINCT FROM p.specialty_id) AS specialty_disagrees,
       round(100.0 * count(*) FILTER (WHERE e.specialty_id IS DISTINCT FROM p.specialty_id) / count(*), 2) AS pct
FROM encounters e JOIN providers p USING (provider_id);

\echo '== P05b Where the disagreements fall (top pairs)'
SELECT se.specialty_name AS on_encounter, sp.specialty_name AS on_provider, count(*) AS encounters
FROM encounters e JOIN providers p USING (provider_id)
JOIN specialties se ON se.specialty_id = e.specialty_id
JOIN specialties sp ON sp.specialty_id = p.specialty_id
WHERE e.specialty_id <> p.specialty_id
GROUP BY 1, 2 ORDER BY 3 DESC LIMIT 10;

\echo '== P05c Is the disagreement clustered in time or on a few providers?'
SELECT (SELECT count(DISTINCT provider_id) FROM encounters e JOIN providers p USING (provider_id) WHERE e.specialty_id <> p.specialty_id) AS providers_involved,
       (SELECT min(admission_date) FROM encounters e JOIN providers p USING (provider_id) WHERE e.specialty_id <> p.specialty_id) AS first_seen,
       (SELECT max(admission_date) FROM encounters e JOIN providers p USING (provider_id) WHERE e.specialty_id <> p.specialty_id) AS last_seen;

\echo '== P06 Dates: missing, reversed, same-day, future'
SELECT visit_type, count(*) AS encounters,
       count(*) FILTER (WHERE discharge_date IS NULL)               AS never_discharged,
       count(*) FILTER (WHERE discharge_date < admission_date)      AS discharge_before_admission,
       count(*) FILTER (WHERE discharge_date = admission_date)      AS same_day,
       count(*) FILTER (WHERE admission_date > DATE '2026-08-31' OR discharge_date > DATE '2026-12-31') AS after_extract
FROM encounters GROUP BY 1 ORDER BY 1;

\echo '== P07 Discharge disposition by visit type (death, planned returns, transfers)'
SELECT visit_type, discharge_disposition, count(*) AS encounters
FROM encounters GROUP BY 1, 2 ORDER BY 1, 3 DESC;

\echo '== P08 Bills per encounter (one encounter is not always one bill)'
SELECT bills_per_encounter, count(*) AS encounters
FROM (SELECT e.encounter_id, count(b.billing_id) AS bills_per_encounter
      FROM encounters e LEFT JOIN billing b USING (encounter_id) GROUP BY 1) x
GROUP BY 1 ORDER BY 1;

\echo '== P08b Encounters with 2 bills: true duplicates or separate charges?'
SELECT count(*) AS encounters_with_2plus_bills,
       count(*) FILTER (WHERE same_amount) AS identical_amount,
       count(*) FILTER (WHERE same_date)   AS identical_bill_date
FROM (SELECT encounter_id, count(DISTINCT charge_amount) = 1 AS same_amount, count(DISTINCT billed_at) = 1 AS same_date
      FROM billing GROUP BY 1 HAVING count(*) > 1) x;

\echo '== P09 Negative, zero and odd charges'
SELECT count(*) FILTER (WHERE charge_amount < 0)  AS negative_charges,
       sum(charge_amount) FILTER (WHERE charge_amount < 0) AS negative_total,
       count(*) FILTER (WHERE charge_amount = 0)  AS zero_charges,
       count(*) FILTER (WHERE paid_amount > charge_amount AND charge_amount > 0) AS paid_more_than_charged,
       count(*) FILTER (WHERE charge_amount IS NULL) AS null_charges
FROM billing;

\echo '== P09b Negative charges: do they look like refunds of an earlier bill?'
SELECT b.payment_status, b.payer_type, count(*) AS negative_rows,
       count(*) FILTER (WHERE EXISTS (SELECT 1 FROM billing o WHERE o.encounter_id = b.encounter_id AND o.charge_amount > 0)) AS has_positive_bill_same_encounter
FROM billing b WHERE b.charge_amount < 0 GROUP BY 1, 2 ORDER BY 3 DESC;

\echo '== P10 Bill date relative to the encounter'
SELECT count(*) FILTER (WHERE b.billed_at < e.admission_date) AS billed_before_admission,
       count(*) FILTER (WHERE date_trunc('month', b.billed_at) <> date_trunc('month', e.admission_date)) AS billed_in_different_month
FROM billing b JOIN encounters e USING (encounter_id);

\echo '== P11 patients.sex coding'
SELECT coalesce(nullif(sex, ''), '(blank)') AS sex_value, count(*) AS patients FROM patients GROUP BY 1 ORDER BY 2 DESC;

\echo '== P12 Possible duplicate patients (same first name, last name and date of birth)'
SELECT count(*) AS duplicate_groups, sum(n) AS patient_rows_involved
FROM (SELECT count(*) AS n FROM patients GROUP BY lower(first_name), lower(last_name), date_of_birth HAVING count(*) > 1) x;

\echo '== P12b Are duplicates likely the same person? (same city, different registration date)'
SELECT count(*) FILTER (WHERE same_city) AS groups_same_city, count(*) AS groups
FROM (SELECT count(DISTINCT city) = 1 AS same_city FROM patients
      GROUP BY lower(first_name), lower(last_name), date_of_birth HAVING count(*) > 1) x;

\echo '== P13 Patient dates that cannot be true'
SELECT count(*) FILTER (WHERE date_of_birth > registered_at) AS born_after_registration,
       count(*) FILTER (WHERE date_of_birth > DATE '2026-12-01')  AS born_in_future,
       count(*) FILTER (WHERE date_of_birth < DATE '1900-01-01')  AS born_before_1900
FROM patients;

\echo '== P14 ICD-10 codes written more than one way'
SELECT upper(replace(icd10_code, '.', '')) AS normalised_code, string_agg(DISTINCT icd10_code, ' | ') AS spellings, count(*) AS rows
FROM diagnoses GROUP BY 1 HAVING count(DISTINCT icd10_code) > 1 ORDER BY 3 DESC;

\echo '== P15 Primary diagnosis flag per encounter'
SELECT primaries, count(*) AS encounters
FROM (SELECT encounter_id, count(*) FILTER (WHERE is_primary) AS primaries FROM diagnoses GROUP BY 1) x
GROUP BY 1 ORDER BY 1;

\echo '== P16 Provider activity vs hire date and active flag'
SELECT count(*) FILTER (WHERE e.admission_date < p.hired_at) AS encounters_before_provider_hired,
       count(*) FILTER (WHERE NOT p.active)                  AS encounters_by_inactive_providers
FROM encounters e JOIN providers p USING (provider_id);

\echo '== P17 Departments: hospital name repeated on each row (deliberate denormalisation?)'
SELECT hospital_id, count(DISTINCT hospital_name) AS name_spellings, count(*) AS departments
FROM departments GROUP BY 1 ORDER BY 1;

\echo '== P18 Provider department history: what the encounters reveal'
-- Only encounters from the system upgrade (1 Jul 2025) onward record a department.
-- For each provider, follow those encounters in date order and count how often the
-- department changes from one encounter to the next.
WITH post AS (
    SELECT e.provider_id, e.admission_date, e.department_id,
           lag(e.department_id) OVER (PARTITION BY e.provider_id ORDER BY e.admission_date, e.encounter_id) AS prev_dept
    FROM encounters e
    WHERE e.department_id IS NOT NULL
      AND EXISTS (SELECT 1 FROM providers p WHERE p.provider_id = e.provider_id)
), per_provider AS (
    SELECT p.provider_id, p.department_id AS current_dept,
           count(po.*)                                         AS post_upgrade_encounters,
           count(DISTINCT po.department_id)                    AS depts_seen,
           count(*) FILTER (WHERE po.department_id <> po.prev_dept) AS dept_changes,
           (array_agg(po.department_id ORDER BY po.admission_date DESC))[1] AS latest_dept
    FROM providers p LEFT JOIN post po USING (provider_id)
    GROUP BY p.provider_id, p.department_id
)
SELECT CASE
         WHEN post_upgrade_encounters = 0                 THEN 'D: no encounters since upgrade (nothing to infer)'
         WHEN depts_seen = 1 AND latest_dept = current_dept THEN 'A: one department throughout, matches current'
         WHEN depts_seen = 2 AND dept_changes = 1 AND latest_dept = current_dept THEN 'B: one clean move, ends in current dept'
         ELSE 'C: mixed or conflicting departments'
       END AS provider_group,
       count(*) AS providers,
       round(avg(post_upgrade_encounters)) AS avg_encounters_each,
       sum(dept_changes) AS total_changes
FROM per_provider GROUP BY 1 ORDER BY 1;

\echo '== P18b Encounters recorded in a department other than the provider''s current one'
SELECT count(*) AS post_upgrade_encounters,
       count(*) FILTER (WHERE e.department_id <> p.department_id) AS in_other_department,
       round(100.0 * count(*) FILTER (WHERE e.department_id <> p.department_id) / count(*), 2) AS pct
FROM encounters e JOIN providers p USING (provider_id)
WHERE e.department_id IS NOT NULL;

\echo '== P19 Readmission definition: how big is each hole?'
-- Uses a join on patient (fast) instead of the per-discharge search of the before query.
WITH idx AS (               -- index discharges: encounters that have a discharge date
    SELECT encounter_id, patient_id, visit_type, discharge_date, discharge_disposition, specialty_id
    FROM encounters WHERE discharge_date IS NOT NULL
), pairs AS (               -- every later encounter of the same patient within 0-30 days of discharge
    SELECT i.encounter_id AS index_id, i.visit_type, i.discharge_disposition, i.discharge_date,
           i.specialty_id AS index_specialty, n.specialty_id AS return_specialty,
           n.admission_date - i.discharge_date AS days_after
    FROM idx i JOIN encounters n
      ON n.patient_id = i.patient_id AND n.encounter_id <> i.encounter_id
     AND n.admission_date BETWEEN i.discharge_date AND i.discharge_date + 30
), flags AS (
    SELECT index_id, visit_type, discharge_disposition, discharge_date,
           bool_or(days_after = 0)                       AS has_same_day_return,
           bool_and(days_after = 0)                      AS only_same_day_return,
           bool_or(index_specialty <> return_specialty)  AS return_in_other_specialty
    FROM pairs GROUP BY 1, 2, 3, 4
)
SELECT 'index discharges (denominator)'                 AS measure, (SELECT count(*) FROM idx) AS encounters
UNION ALL SELECT '  of which outpatient visits',          (SELECT count(*) FROM idx WHERE visit_type = 'outpatient')
UNION ALL SELECT '  of which discharged in last 30 days (follow-up not observable)', (SELECT count(*) FROM idx WHERE discharge_date > DATE '2026-08-31' - 30)
UNION ALL SELECT '  of which patient died (expired)',     (SELECT count(*) FROM idx WHERE discharge_disposition = 'expired')
UNION ALL SELECT 'readmitted by the literal definition', count(*) FROM flags
UNION ALL SELECT '  only return is same day as discharge', count(*) FROM flags WHERE only_same_day_return
UNION ALL SELECT '  index was a planned readmission',      count(*) FROM flags WHERE discharge_disposition = 'planned_readmission'
UNION ALL SELECT '  index was a transfer',                 count(*) FROM flags WHERE discharge_disposition = 'transferred'
UNION ALL SELECT '  index patient had died (impossible return)', count(*) FROM flags WHERE discharge_disposition = 'expired'
UNION ALL SELECT '  return was in a different specialty',  count(*) FROM flags WHERE return_in_other_specialty
UNION ALL SELECT 'discharges with no discharge date (excluded silently)', (SELECT count(*) FROM encounters WHERE discharge_date IS NULL)
UNION ALL SELECT 'encounters overlapping another of same patient', (
    SELECT count(DISTINCT a.encounter_id) FROM encounters a JOIN encounters b
      ON a.patient_id = b.patient_id AND a.encounter_id <> b.encounter_id
     AND b.admission_date > a.admission_date AND b.admission_date < a.discharge_date);
     
\echo '== P20 Value of duplicate bills (same encounter, same amount, same date)'
SELECT count(*) AS extra_copies, sum(charge_amount) AS extra_value,
       round(100.0 * sum(charge_amount) / (SELECT sum(charge_amount) FROM billing), 3) AS pct_of_all_charges
FROM (SELECT charge_amount,
             row_number() OVER (PARTITION BY encounter_id, charge_amount, billed_at ORDER BY billing_id) AS copy_no
      FROM billing) x
WHERE copy_no > 1;

\echo '== P21 Effect of two ICD-10 spellings on the Q2 answer'
SELECT (SELECT count(*) FROM (SELECT d.icd10_code, p.cpt_code FROM diagnoses d JOIN procedures p USING (encounter_id) GROUP BY 1, 2) a) AS combinations_as_written,
       (SELECT count(*) FROM (SELECT upper(replace(d.icd10_code, '.', '')), p.cpt_code FROM diagnoses d JOIN procedures p USING (encounter_id) GROUP BY 1, 2) b) AS combinations_after_normalising,
       (SELECT round(100.0 * count(*) FILTER (WHERE icd10_code LIKE '%.%') / count(*), 1) FROM diagnoses) AS pct_codes_with_dot;