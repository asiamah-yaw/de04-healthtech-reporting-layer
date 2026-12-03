-- 02_refresh.sql - fill (or refill) the reporting layer from the clinical schema.
-- Plain SQL, run top to bottom, so anyone on the team can read what it does.
--
-- Safe to run twice: it rebuilds the facts and summaries from scratch inside ONE
-- transaction, so running it again gives the same result (idempotent), and anyone
-- reading a report during the refresh sees either the old numbers or the new ones,
-- never a half-loaded mix.
-- Safe to run twice AT THE SAME TIME: it takes a lock first; a second copy finds the
-- lock held, logs "skipped", and stops (see ADR-005).
--
-- Order of steps: lock -> log start -> dimensions -> provider history (Type 2)
--                 -> facts -> bridges -> summaries -> log success -> commit -> statistics
--
-- Run:  psql -d healthtech_x4 -v ON_ERROR_STOP=1 -f sql/03_load/02_refresh.sql

\set ON_ERROR_STOP on
SET search_path TO reporting;

-- ---- 1. Only one refresh at a time --------------------------------------------
-- pg_try_advisory_lock returns false immediately (no waiting) if another session holds it.
SELECT pg_try_advisory_lock(20260401) AS got_lock \gset
\if :got_lock
\else
    INSERT INTO refresh_log (status, finished_at, notes)
    VALUES ('skipped_already_running', now(), 'another refresh held the lock');
    \echo 'Another refresh is already running. This one did nothing.'
    \quit
\endif

-- ---- 1b. Close off any earlier run that crashed ------------------------------------
-- This run holds the lock, so no other refresh can be running right now. A row still
-- marked "running" therefore belongs to a run that crashed or was stopped. Marking it
-- "failed" lets the health check clear once a later refresh has succeeded, instead of
-- reporting the old crash for ever. (Found by testing a real crash, then a re-run.)
UPDATE refresh_log
SET status = 'failed', finished_at = now(),
    notes = concat_ws('; ', notes, 'never finished; closed by the next refresh')
WHERE status = 'running';

-- ---- 2. Log the start (committed on its own, so a crash leaves a visible "running") --
INSERT INTO refresh_log (status) VALUES ('running') RETURNING run_id \gset

-- REPEATABLE READ: every statement below reads the clinical tables as they were at the
-- first one. On a live system, a bill saved half way through the load cannot point to a
-- visit the load has not seen (it would otherwise land under "Unknown").
BEGIN ISOLATION LEVEL REPEATABLE READ;

-- ---- 3. Small dimensions: insert new rows, update changed names ---------------
INSERT INTO dim_specialty (specialty_sk, specialty_name)
SELECT specialty_id, specialty_name FROM clinical.specialties
ON CONFLICT (specialty_sk) DO UPDATE SET specialty_name = EXCLUDED.specialty_name;

INSERT INTO dim_department (department_sk, department_name, hospital_id, hospital_name)
SELECT department_id, department_name, hospital_id, hospital_name FROM clinical.departments
ON CONFLICT (department_sk) DO UPDATE SET department_name = EXCLUDED.department_name,
    hospital_id = EXCLUDED.hospital_id, hospital_name = EXCLUDED.hospital_name;

INSERT INTO dim_patient (patient_sk, sex, date_of_birth, possible_duplicate)
SELECT p.patient_id,
       CASE WHEN upper(p.sex) IN ('F', 'FEMALE', '2') THEN 'F'     -- 10 codings -> 3 (finding P11)
            WHEN upper(p.sex) IN ('M', 'MALE', '1')   THEN 'M'
            ELSE 'U' END,
       p.date_of_birth,
       count(*) OVER (PARTITION BY lower(p.first_name), lower(p.last_name), p.date_of_birth) > 1
FROM clinical.patients p
ON CONFLICT (patient_sk) DO UPDATE SET sex = EXCLUDED.sex, date_of_birth = EXCLUDED.date_of_birth,
    possible_duplicate = EXCLUDED.possible_duplicate;

-- Diagnosis codes standardised: "E11.9" and "E119" become one code (finding F-03)
INSERT INTO dim_diagnosis (icd10_code, icd10_description)
SELECT upper(replace(icd10_code, '.', '')), min(icd10_description)
FROM clinical.diagnoses GROUP BY 1
ON CONFLICT (icd10_code) DO UPDATE SET icd10_description = EXCLUDED.icd10_description;

INSERT INTO dim_procedure (cpt_code, cpt_description)
SELECT cpt_code, min(cpt_description) FROM clinical.procedures GROUP BY 1
ON CONFLICT (cpt_code) DO UPDATE SET cpt_description = EXCLUDED.cpt_description;

INSERT INTO dim_date (date_key, full_date, month_start, year, month_number, month_name, quarter)
SELECT to_char(d, 'YYYYMMDD')::int, d, date_trunc('month', d)::date,
       extract(year FROM d)::int, extract(month FROM d)::int, to_char(d, 'Mon'),
       extract(quarter FROM d)::int
FROM generate_series(
        (SELECT least(min(admission_date), min(discharge_date)) FROM clinical.encounters),
        (SELECT greatest(max(admission_date), max(discharge_date)) + 60 FROM clinical.encounters),
        interval '1 day') AS g(d)
ON CONFLICT (date_key) DO NOTHING;
INSERT INTO dim_date (date_key, full_date, month_start, year, month_number, month_name, quarter)
SELECT DISTINCT to_char(billed_at, 'YYYYMMDD')::int, billed_at, date_trunc('month', billed_at)::date,
       extract(year FROM billed_at)::int, extract(month FROM billed_at)::int, to_char(billed_at, 'Mon'),
       extract(quarter FROM billed_at)::int
FROM clinical.billing
ON CONFLICT (date_key) DO NOTHING;

-- ---- 4. Provider department history (Type 2) -----------------------------------
-- 4a. A provider whose department in the clinical system differs from their current
--     version: close that version as of yesterday. IS DISTINCT FROM also catches NULLs.
UPDATE dim_provider d
   SET valid_to = current_date - 1, is_current = false
  FROM clinical.providers p
 WHERE d.provider_id = p.provider_id
   AND d.is_current
   AND d.department_sk IS DISTINCT FROM p.department_id;

-- 4b. Any provider with no current version (just closed above, or brand new): open one.
INSERT INTO dim_provider (provider_id, full_name, specialty_sk, department_sk,
                          valid_from, history_source, confidence)
SELECT p.provider_id, p.full_name, coalesce(sp.specialty_sk, 0), coalesce(dp.department_sk, 0),
       CASE WHEN EXISTS (SELECT 1 FROM dim_provider o WHERE o.provider_id = p.provider_id)
            THEN current_date                                   -- a move noticed today
            ELSE coalesce(p.hired_at, DATE '1900-01-01') END,   -- a provider we have never seen
       'detected_by_refresh', 'high'
FROM clinical.providers p
LEFT JOIN dim_specialty  sp ON sp.specialty_sk  = p.specialty_id
LEFT JOIN dim_department dp ON dp.department_sk = p.department_id
WHERE NOT EXISTS (SELECT 1 FROM dim_provider d WHERE d.provider_id = p.provider_id AND d.is_current);

-- 4c. Names are not history: correct them on the current version only (Type 1).
UPDATE dim_provider d SET full_name = p.full_name
  FROM clinical.providers p
 WHERE d.provider_id = p.provider_id AND d.is_current AND d.full_name IS DISTINCT FROM p.full_name;

-- ---- 5. fact_encounter (one row per encounter) ---------------------------------
-- A private working copy of the visits, with an index, so the readmission search
-- can jump straight to each patient's visits instead of reading them all.
-- (This index lives on our copy only; the clinical schema gets no index.)
CREATE TEMP TABLE enc ON COMMIT DROP AS
SELECT e.encounter_id, e.patient_id, e.provider_id, e.visit_type,
       e.admission_date, e.discharge_date, e.discharge_disposition, e.department_id,
       coalesce(p.specialty_id, e.specialty_id) AS specialty_id   -- provider's specialty wins (F-06)
FROM clinical.encounters e
LEFT JOIN clinical.providers p ON p.provider_id = e.provider_id;
CREATE INDEX ON enc (patient_id, admission_date);
ANALYZE enc;

SELECT max(admission_date) AS data_end FROM enc \gset

DELETE FROM fact_encounter;

INSERT INTO fact_encounter (
    encounter_id, patient_sk, provider_sk, specialty_sk, department_sk, department_source,
    admission_date_key, discharge_date_key, visit_type, discharge_disposition,
    valid_discharge, days_to_next_admission, readmitted_30d, next_visit_other_specialty,
    follow_up_complete, counts_in_adjusted_rate, readmitted_adjusted)
SELECT e.encounter_id,
       coalesce(pt.patient_sk, 0),
       coalesce(pv.provider_sk, 0),
       coalesce(sp.specialty_sk, 0),
       coalesce(rd.department_sk, pv.department_sk, 0),
       CASE WHEN rd.department_sk IS NOT NULL THEN 'recorded'
            WHEN pv.provider_sk IS NOT NULL   THEN 'inferred'
            ELSE 'unknown' END,
       to_char(e.admission_date, 'YYYYMMDD')::int,
       to_char(e.discharge_date, 'YYYYMMDD')::int,
       e.visit_type, e.discharge_disposition,
       x.valid_discharge,
       nx.next_admission - e.discharge_date,
       coalesce(nx.next_admission - e.discharge_date BETWEEN 0 AND 30, false),
       nx.next_specialty IS DISTINCT FROM e.specialty_id AND nx.next_admission IS NOT NULL,
       x.follow_up_complete,
       x.adjusted,
       x.adjusted AND coalesce(ni.next_inpatient - e.discharge_date BETWEEN 1 AND 30, false)
FROM enc e
LEFT JOIN dim_patient    pt ON pt.patient_sk    = e.patient_id
LEFT JOIN dim_specialty  sp ON sp.specialty_sk  = e.specialty_id
LEFT JOIN dim_department rd ON rd.department_sk = e.department_id
LEFT JOIN dim_provider   pv ON pv.provider_id   = e.provider_id
                           AND e.admission_date BETWEEN pv.valid_from AND pv.valid_to
CROSS JOIN LATERAL (SELECT
       e.discharge_date IS NOT NULL AND e.discharge_date >= e.admission_date        AS valid_discharge,
       e.discharge_date IS NOT NULL AND e.discharge_date <= :'data_end'::date - 30  AS follow_up_complete,
       e.visit_type = 'inpatient'
         AND e.discharge_date IS NOT NULL AND e.discharge_date >= e.admission_date
         AND e.discharge_date <= :'data_end'::date - 30
         AND e.discharge_disposition NOT IN ('expired', 'planned_readmission', 'transferred')
         AND pt.patient_sk IS NOT NULL                                              AS adjusted) x
-- the patient's next other visit on or after this discharge (brief's literal rule)
LEFT JOIN LATERAL (
    SELECT n.admission_date AS next_admission, n.specialty_id AS next_specialty
    FROM enc n
    WHERE n.patient_id = e.patient_id AND n.admission_date >= e.discharge_date
      AND n.encounter_id <> e.encounter_id
    ORDER BY n.admission_date, n.encounter_id
    LIMIT 1) nx ON e.discharge_date IS NOT NULL
-- the patient's next inpatient admission after this discharge (adjusted rule only)
LEFT JOIN LATERAL (
    SELECT n.admission_date AS next_inpatient
    FROM enc n
    WHERE n.patient_id = e.patient_id AND n.admission_date > e.discharge_date
      AND n.encounter_id <> e.encounter_id AND n.visit_type = 'inpatient'
    ORDER BY n.admission_date
    LIMIT 1) ni ON x.adjusted;

-- ---- 6. fact_billing (one row per distinct bill) --------------------------------
DELETE FROM fact_billing;
INSERT INTO fact_billing (billing_id, encounter_id, specialty_sk, billed_date_key,
                          charge_amount, paid_amount, payer_type, payment_status)
SELECT b.billing_id, b.encounter_id,
       coalesce(f.specialty_sk, 0),              -- bill with no visit -> Unknown (F-05)
       to_char(b.billed_at, 'YYYYMMDD')::int,
       b.charge_amount, b.paid_amount, b.payer_type, b.payment_status
FROM (SELECT b.*, row_number() OVER (PARTITION BY encounter_id, charge_amount, billed_at
                                     ORDER BY billing_id) AS copy_no
      FROM clinical.billing b) b
LEFT JOIN fact_encounter f ON f.encounter_id = b.encounter_id
WHERE b.copy_no = 1;                             -- exact duplicate lines counted once (F-04)

-- ---- 7. Bridges (many-to-many) ---------------------------------------------------
DELETE FROM bridge_encounter_diagnosis;
INSERT INTO bridge_encounter_diagnosis (encounter_id, diagnosis_sk)
SELECT DISTINCT d.encounter_id, dd.diagnosis_sk
FROM clinical.diagnoses d
JOIN dim_diagnosis dd ON dd.icd10_code = upper(replace(d.icd10_code, '.', ''));

DELETE FROM bridge_encounter_procedure;
INSERT INTO bridge_encounter_procedure (encounter_id, procedure_sk)
SELECT DISTINCT p.encounter_id, dp.procedure_sk
FROM clinical.procedures p
JOIN dim_procedure dp ON dp.cpt_code = p.cpt_code;

-- ---- 8. Pre-computed answers -----------------------------------------------------
DELETE FROM agg_specialty_month;
INSERT INTO agg_specialty_month
SELECT f.specialty_sk, d.month_start, f.visit_type, count(*), count(DISTINCT f.patient_sk)
FROM fact_encounter f JOIN dim_date d ON d.date_key = f.admission_date_key
GROUP BY 1, 2, 3;

DELETE FROM agg_dx_px_combination;
INSERT INTO agg_dx_px_combination
SELECT bd.diagnosis_sk, bp.procedure_sk, count(*)      -- bridges have one row per pair, so count(*) = encounters
FROM bridge_encounter_diagnosis bd
JOIN bridge_encounter_procedure bp USING (encounter_id)
GROUP BY 1, 2;

DELETE FROM agg_readmission_month;
INSERT INTO agg_readmission_month
SELECT f.specialty_sk, d.month_start,
       count(*),
       count(*) FILTER (WHERE f.readmitted_30d),
       count(*) FILTER (WHERE f.counts_in_adjusted_rate),
       count(*) FILTER (WHERE f.readmitted_adjusted)
FROM fact_encounter f JOIN dim_date d ON d.date_key = f.discharge_date_key
WHERE f.discharge_date_key IS NOT NULL
GROUP BY 1, 2;

DELETE FROM agg_revenue_month;
INSERT INTO agg_revenue_month
SELECT b.specialty_sk, d.month_start, sum(b.charge_amount), count(*)
FROM fact_billing b JOIN dim_date d ON d.date_key = b.billed_date_key
GROUP BY 1, 2;

-- ---- 9. Record what the clinical system held, from the same snapshot as the load -------
-- The health check compares the layer with these figures, so it never has to read the
-- clinical tables during the day, and new visits arriving after the refresh do not
-- make it raise false alarms.
UPDATE refresh_log r SET
       src_visits       = (SELECT count(*) FROM clinical.encounters),
       src_latest_visit = (SELECT max(admission_date) FROM clinical.encounters),
       src_bills        = b.bills,
       src_revenue      = b.revenue
  FROM (SELECT count(*) FILTER (WHERE copy_no = 1) AS bills,               -- exact duplicates once (F-04)
               sum(charge_amount) FILTER (WHERE copy_no = 1) AS revenue
          FROM (SELECT charge_amount, row_number() OVER (PARTITION BY encounter_id, charge_amount, billed_at
                                                         ORDER BY billing_id) AS copy_no
                  FROM clinical.billing) x) b
 WHERE r.run_id = :run_id;

-- ---- 10. Done: log success and commit everything at once --------------------------
UPDATE refresh_log SET status = 'succeeded', finished_at = clock_timestamp(),
       notes = format('encounters=%s bills=%s', (SELECT count(*) FROM fact_encounter), (SELECT count(*) FROM fact_billing))
 WHERE run_id = :run_id;

COMMIT;

-- ---- 11. Fresh statistics so the planner knows the new sizes --------------------
ANALYZE reporting.fact_encounter, reporting.fact_billing,
        reporting.bridge_encounter_diagnosis, reporting.bridge_encounter_procedure,
        reporting.agg_specialty_month, reporting.agg_dx_px_combination,
        reporting.agg_readmission_month, reporting.agg_revenue_month, reporting.dim_provider;

-- The advisory lock belongs to this session: if the refresh stops anywhere, even in a
-- crash, the lock is released automatically when the session ends, so it cannot stick.
SELECT pg_advisory_unlock(20260401) AS released_lock \gset
SELECT run_id, status, finished_at - started_at AS took, notes FROM refresh_log WHERE run_id = :run_id;