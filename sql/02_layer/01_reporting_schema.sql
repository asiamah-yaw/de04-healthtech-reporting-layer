-- 01_reporting_schema.sql - the reporting layer's tables (a star schema).
-- Lives in its own schema, "reporting", next to "clinical". Nothing here changes
-- the clinical schema: the load only READS from it.
--
-- Grain of the central table (fact_encounter): ONE ROW PER ENCOUNTER (a patient's visit).
-- Billing has its own fact (one row per distinct bill) because one visit can have
-- 0, 1 or 2 bills, and some bills have no visit at all.
--
-- Run once:  psql -d healthtech_x4 -f sql/02_layer/01_reporting_schema.sql
-- Re-running it DROPS the reporting schema (including provider history) and starts again.

\set ON_ERROR_STOP on
-- One transaction: if any statement fails, nothing is dropped or created, so a
-- broken run cannot leave a half-built reporting schema behind.
BEGIN;

DROP SCHEMA IF EXISTS reporting CASCADE;
CREATE SCHEMA reporting;
SET search_path TO reporting;

-- ---------------------------------------------------------------- dimensions
-- Surrogate keys (*_sk) are the layer's own numbers. Facts point at them, not at the
-- clinical ids, because one provider can have several versions (see dim_provider),
-- and because "Unknown" rows (sk = 0) catch references to things that do not exist.

CREATE TABLE dim_date (
    date_key      integer PRIMARY KEY,          -- 20250714
    full_date     date    NOT NULL UNIQUE,
    month_start   date    NOT NULL,             -- 2025-07-01, what every monthly report groups by
    year          integer NOT NULL,
    month_number  integer NOT NULL,
    month_name    text    NOT NULL,
    quarter       integer NOT NULL
);

CREATE TABLE dim_specialty (
    specialty_sk   integer PRIMARY KEY,         -- = clinical specialty_id; 0 = Unknown
    specialty_name text NOT NULL
);

CREATE TABLE dim_department (
    department_sk   integer PRIMARY KEY,        -- = clinical department_id; 0 = Unknown
    department_name text NOT NULL,
    hospital_id     integer,
    hospital_name   text
);

CREATE TABLE dim_patient (
    patient_sk           integer PRIMARY KEY,   -- = clinical patient_id; 0 = Unknown
    sex                  text,                  -- standardised to F / M / U
    date_of_birth        date,
    possible_duplicate   boolean NOT NULL DEFAULT false  -- same name + birth date as another record (finding F-08)
);

-- Type 2 slowly changing dimension: one row per VERSION of a provider.
-- When a provider changes department, the old row is closed (valid_to, is_current=false)
-- and a new row starts. Facts point at the version that was valid on the visit date.
CREATE TABLE dim_provider (
    provider_sk     bigserial PRIMARY KEY,
    provider_id     integer NOT NULL,
    full_name       text,
    specialty_sk    integer NOT NULL,
    department_sk   integer NOT NULL,
    valid_from      date    NOT NULL,
    valid_to        date    NOT NULL DEFAULT DATE '9999-12-31',
    is_current      boolean NOT NULL DEFAULT true,
    history_source  text    NOT NULL,           -- recorded_on_visits | assumed_before_upgrade | detected_by_refresh | unknown
    confidence      text    NOT NULL            -- high | medium | low
);
-- Makes two "current" rows for one provider impossible (the classic Type 2 failure).
CREATE UNIQUE INDEX dim_provider_one_current ON dim_provider (provider_id) WHERE is_current;
CREATE INDEX dim_provider_lookup ON dim_provider (provider_id, valid_from, valid_to);

CREATE TABLE dim_diagnosis (
    diagnosis_sk      serial PRIMARY KEY,
    icd10_code        text NOT NULL UNIQUE,      -- standardised: dot removed, upper case (finding F-03)
    icd10_description text
);

CREATE TABLE dim_procedure (
    procedure_sk     serial PRIMARY KEY,
    cpt_code         text NOT NULL UNIQUE,
    cpt_description  text
);

-- ---------------------------------------------------------------- facts
CREATE TABLE fact_encounter (
    encounter_id            integer PRIMARY KEY,  -- one row per encounter: the grain
    patient_sk              integer NOT NULL,
    provider_sk             bigint  NOT NULL,     -- version valid on the admission date
    specialty_sk            integer NOT NULL,     -- provider's specialty; visit copy only if provider unknown (F-06)
    department_sk           integer NOT NULL,     -- as recorded on the visit; inferred before the upgrade
    department_source       text    NOT NULL,     -- recorded | inferred | unknown
    admission_date_key      integer NOT NULL,
    discharge_date_key      integer,
    visit_type              text    NOT NULL,
    discharge_disposition   text,
    -- readmission facts, worked out once at load time (Q3)
    valid_discharge         boolean NOT NULL,     -- has a discharge date, not before admission (F-07)
    days_to_next_admission  integer,              -- from this discharge to the patient's next other visit
    readmitted_30d          boolean NOT NULL DEFAULT false,  -- the brief's literal rule
    next_visit_other_specialty boolean,
    follow_up_complete      boolean NOT NULL,     -- 30 days of data exist after the discharge
    counts_in_adjusted_rate boolean NOT NULL,     -- inpatient, valid, alive, not planned/transfer, follow-up complete
    readmitted_adjusted     boolean NOT NULL DEFAULT false   -- 1-30 days, under the adjusted rule
);

-- Separate fact for money: one row per distinct bill (exact duplicate lines removed, F-04).
CREATE TABLE fact_billing (
    billing_id       integer PRIMARY KEY,
    encounter_id     integer,                   -- may point at no encounter (F-05)
    specialty_sk     integer NOT NULL,          -- same rule as fact_encounter; 0 if the visit does not exist
    billed_date_key  integer NOT NULL,
    charge_amount    numeric(12,2) NOT NULL,
    paid_amount      numeric(12,2),
    payer_type       text,
    payment_status   text
);

-- ---------------------------------------------------------------- bridges (many-to-many)
-- One encounter has many diagnoses and many procedures. These hold one row per pair,
-- duplicates removed. Never sum money through them: they repeat the encounter.
CREATE TABLE bridge_encounter_diagnosis (
    encounter_id integer NOT NULL,
    diagnosis_sk integer NOT NULL,
    PRIMARY KEY (encounter_id, diagnosis_sk)
);
CREATE TABLE bridge_encounter_procedure (
    encounter_id integer NOT NULL,
    procedure_sk integer NOT NULL,
    PRIMARY KEY (encounter_id, procedure_sk)
);

-- ---------------------------------------------------------------- pre-computed answers
-- Built from the facts at the end of every refresh, so the four questions read a few
-- hundred or thousand ready rows instead of millions.

-- Q1. Distinct patients do NOT add up across months or visit types, so they are stored at
-- exactly the grain the question asks (specialty x month x visit type) and nowhere coarser.
CREATE TABLE agg_specialty_month (
    specialty_sk       integer NOT NULL,
    month_start        date    NOT NULL,
    visit_type         text    NOT NULL,
    encounters         integer NOT NULL,
    distinct_patients  integer NOT NULL,
    PRIMARY KEY (specialty_sk, month_start, visit_type)
);

-- Q2. Counted as distinct encounters per (diagnosis, procedure) pair.
CREATE TABLE agg_dx_px_combination (
    diagnosis_sk          integer NOT NULL,
    procedure_sk          integer NOT NULL,
    encounters_with_both  integer NOT NULL,
    PRIMARY KEY (diagnosis_sk, procedure_sk)
);

-- Q3. Counts (which DO add up), so any period's rate = sum(readmissions) / sum(discharges).
CREATE TABLE agg_readmission_month (
    specialty_sk            integer NOT NULL,
    month_start             date    NOT NULL,   -- month of the discharge
    discharges              integer NOT NULL,   -- literal rule denominator
    readmissions            integer NOT NULL,   -- literal rule numerator
    adjusted_discharges     integer NOT NULL,
    adjusted_readmissions   integer NOT NULL,
    PRIMARY KEY (specialty_sk, month_start)
);

-- Q4. Revenue adds up, so monthly totals can be rolled into quarters or years.
CREATE TABLE agg_revenue_month (
    specialty_sk   integer NOT NULL,
    month_start    date    NOT NULL,
    revenue        numeric(14,2) NOT NULL,
    bills          integer NOT NULL,
    PRIMARY KEY (specialty_sk, month_start)
);

-- ---------------------------------------------------------------- refresh bookkeeping
CREATE TABLE refresh_log (
    run_id        bigserial PRIMARY KEY,
    started_at    timestamptz NOT NULL DEFAULT now(),
    finished_at   timestamptz,
    status        text NOT NULL,                -- running | succeeded | failed | skipped_already_running
    as_of_date    date NOT NULL DEFAULT current_date,
    notes         text,
    -- what the clinical system held at this refresh (same snapshot as the load);
    -- the health check compares the layer with these instead of reading clinical by day
    src_visits        bigint,
    src_bills         bigint,
    src_revenue       numeric,
    src_latest_visit  date
);

-- Fixed "Unknown" members, so a reference to something missing is counted, not dropped.
INSERT INTO dim_specialty  VALUES (0, 'Unknown');
INSERT INTO dim_department VALUES (0, 'Unknown', NULL, NULL);
INSERT INTO dim_patient    VALUES (0, 'U', NULL, false);
INSERT INTO dim_provider (provider_sk, provider_id, full_name, specialty_sk, department_sk, valid_from, history_source, confidence)
VALUES (0, 0, 'Unknown provider', 0, 0, DATE '1900-01-01', 'unknown', 'low');

COMMIT;
