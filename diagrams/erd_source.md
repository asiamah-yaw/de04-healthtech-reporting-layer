# ERD: clinical source system (as extracted)

Eight tables, primary keys on all of them, **no foreign keys and no other indexes**. The lines below are the relationships the data *uses*; none of them is enforced by the database. Each line carries the number of rows that break it, measured by `sql/00_profiling/profile_checks.sql` (sample extract, check P02).

```mermaid
erDiagram
    SPECIALTIES ||--o{ PROVIDERS : "has (0 broken)"
    DEPARTMENTS ||--o{ PROVIDERS : "currently employs (0 broken)"
    PATIENTS    ||--o{ ENCOUNTERS : "has (95 visits point to no patient)"
    PROVIDERS   ||--o{ ENCOUNTERS : "sees (240 visits point to no provider)"
    DEPARTMENTS |o--o{ ENCOUNTERS : "hosts (empty before 2025-07-01)"
    SPECIALTIES ||--o{ ENCOUNTERS : "copy written by front end (1.01% disagree with provider)"
    ENCOUNTERS  ||--o{ DIAGNOSES : "records (0 broken)"
    ENCOUNTERS  ||--o{ PROCEDURES : "records (0 broken)"
    ENCOUNTERS  |o--o{ BILLING : "is billed by (311 bills point to no visit)"

    SPECIALTIES {
        integer specialty_id PK
        text specialty_name
    }
    DEPARTMENTS {
        integer department_id PK
        text department_name
        integer hospital_id
        text hospital_name "repeated on every row"
    }
    PROVIDERS {
        integer provider_id PK
        text full_name
        integer specialty_id
        integer department_id "CURRENT only, no history"
        text npi
        boolean active
        date hired_at
    }
    PATIENTS {
        integer patient_id PK
        text first_name
        text last_name
        date date_of_birth
        text sex "10 different codings"
        text city
        text region
        date registered_at
    }
    ENCOUNTERS {
        integer encounter_id PK
        integer patient_id
        integer provider_id
        integer department_id "added by 2025-07-01 upgrade"
        text visit_type
        date admission_date
        date discharge_date "null if never closed"
        text admission_source
        text discharge_disposition
        integer specialty_id "denormalised copy"
    }
    DIAGNOSES {
        integer diagnosis_id PK
        integer encounter_id
        text icd10_code "two spellings"
        text icd10_description
        boolean is_primary
        date diagnosed_at
    }
    PROCEDURES {
        integer procedure_id PK
        integer encounter_id
        text cpt_code
        text cpt_description
        date performed_at
        integer provider_id
    }
    BILLING {
        integer billing_id PK
        integer encounter_id
        numeric charge_amount
        text payer_type
        date billed_at
        numeric paid_amount
        text payment_status
    }
```

Read aloud: one patient has many encounters; one provider sees many encounters; one encounter records many diagnoses and many procedures; one encounter is billed by zero, one or two bills (and 311 bills belong to no encounter at all).