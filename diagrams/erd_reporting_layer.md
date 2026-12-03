# ERD: reporting layer (schema `reporting`)

**Grain of the central table: one row of `fact_encounter` is one patient visit (encounter).**

A star: two fact tables (visits, bills) share the same date and specialty dimensions, so visit counts and revenue line up. Two bridges hold the many diagnoses and procedures of each visit. Four small summary tables are built from the facts at every refresh and answer the four questions. `dim_provider` keeps one row per *version* of a provider (Type 2), so a past visit points at the department the provider was in at the time.

```mermaid
erDiagram
    DIM_DATE       ||--o{ FACT_ENCOUNTER : "admission / discharge date"
    DIM_PATIENT    ||--o{ FACT_ENCOUNTER : "patient"
    DIM_PROVIDER   ||--o{ FACT_ENCOUNTER : "provider VERSION valid on the visit date"
    DIM_SPECIALTY  ||--o{ FACT_ENCOUNTER : "specialty (provider's)"
    DIM_DEPARTMENT ||--o{ FACT_ENCOUNTER : "department (recorded or inferred)"
    DIM_DEPARTMENT ||--o{ DIM_PROVIDER : "department of this version"
    DIM_SPECIALTY  ||--o{ DIM_PROVIDER : "specialty"
    FACT_ENCOUNTER ||--o{ BRIDGE_ENCOUNTER_DIAGNOSIS : "has"
    DIM_DIAGNOSIS  ||--o{ BRIDGE_ENCOUNTER_DIAGNOSIS : "appears in"
    FACT_ENCOUNTER ||--o{ BRIDGE_ENCOUNTER_PROCEDURE : "has"
    DIM_PROCEDURE  ||--o{ BRIDGE_ENCOUNTER_PROCEDURE : "appears in"
    FACT_ENCOUNTER |o--o{ FACT_BILLING : "billed by"
    DIM_DATE       ||--o{ FACT_BILLING : "bill date"
    DIM_SPECIALTY  ||--o{ FACT_BILLING : "specialty (Unknown if no visit)"

    FACT_ENCOUNTER {
        integer encounter_id PK "grain: one row per visit"
        integer patient_sk FK
        bigint provider_sk FK
        integer specialty_sk FK
        integer department_sk FK
        text department_source "recorded / inferred / unknown"
        integer admission_date_key FK
        integer discharge_date_key FK
        text visit_type
        text discharge_disposition
        boolean valid_discharge
        integer days_to_next_admission
        boolean readmitted_30d "brief's literal rule"
        boolean counts_in_adjusted_rate
        boolean readmitted_adjusted
    }
    FACT_BILLING {
        integer billing_id PK "one row per distinct bill"
        integer encounter_id
        integer specialty_sk FK
        integer billed_date_key FK
        numeric charge_amount
        numeric paid_amount
    }
    DIM_PROVIDER {
        bigint provider_sk PK "one per version"
        integer provider_id
        integer department_sk FK
        integer specialty_sk FK
        date valid_from
        date valid_to
        boolean is_current "unique per provider when true"
        text history_source
        text confidence "high / medium / low"
    }
    DIM_DATE {
        integer date_key PK
        date full_date
        date month_start
        integer quarter
    }
    DIM_SPECIALTY {
        integer specialty_sk PK "0 = Unknown"
        text specialty_name
    }
    DIM_DEPARTMENT {
        integer department_sk PK "0 = Unknown"
        text department_name
        text hospital_name
    }
    DIM_PATIENT {
        integer patient_sk PK "0 = Unknown"
        text sex "F / M / U"
        boolean possible_duplicate
    }
    DIM_DIAGNOSIS {
        integer diagnosis_sk PK
        text icd10_code "standardised"
    }
    DIM_PROCEDURE {
        integer procedure_sk PK
        text cpt_code
    }
    BRIDGE_ENCOUNTER_DIAGNOSIS {
        integer encounter_id PK
        integer diagnosis_sk PK
    }
    BRIDGE_ENCOUNTER_PROCEDURE {
        integer encounter_id PK
        integer procedure_sk PK
    }
```

## Pre-computed answer tables (rebuilt from the facts at every refresh)

| Table | Grain | Answers | Why it is safe to add up (or not) |
|---|---|---|---|
| `agg_specialty_month` | specialty x month x visit type | Q1 | Visit counts add up; **distinct patients do not**, so they are stored only at this exact grain |
| `agg_dx_px_combination` | diagnosis x procedure | Q2 | Counts of distinct visits per pair |
| `agg_readmission_month` | specialty x discharge month | Q3 | Stores counts, not rates; any period's rate = sum of readmissions / sum of discharges |
| `agg_revenue_month` | specialty x bill month | Q4 | Money adds up |
| `refresh_log` | one row per refresh attempt | refresh health (improvement) | |

## Deliberate denormalisations, and what keeps them right

| Denormalisation | What it buys | What keeps it in step | If it disagrees |
|---|---|---|---|
| Specialty stored on every visit and bill | Monthly reports join 2 tables, not 4 | Rebuilt from the provider at every refresh | The provider's specialty wins (F-06) |
| Hospital name on each department | One less join | Rebuilt at every refresh | Only one spelling exists today (P17) |
| Readmission result stored on each visit | Q3 no longer searches every visit | Recomputed in full at every refresh | Refresh is the single source; tests T06, T07 |
| Summary tables | Answers in milliseconds | Rebuilt in the same transaction as the facts | Tests T04 to T07 check they add back up |