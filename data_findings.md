# Data findings — HealthTech Analytics

## Summary

The clinical extract records care correctly one visit at a time, but it cannot answer leadership's four questions fast enough, and several of its answers would be wrong even if it could.

**Speed (measured on the lab server: 1 CPU, 1 GB memory, PostgreSQL 16, default settings; median of 5 warm runs after 1 cold run):**

| Question | Default size (x4: 554,752 visits) | 3x the default (x12: 1,664,256 visits) |
|---|---|---|
| Q1 How busy is each specialty, by month | 3.0 s | 14.1 s |
| Q2 Which diagnoses and procedures go together | 4.8 s | 40.3 s |
| Q3 Readmission rate by specialty | did not finish in 10 minutes | did not finish in 10 minutes |
| Q4 Revenue by specialty, by month | 2.0 s | 6.0 s |

Q1 and Q2 slow down faster than the data grows (Q2: 8.4x slower for 3x the data), because their working space no longer fits in memory and spills to disk (plan: `measurements/plans/before_q2_dx_px_combinations_x12.txt`, "external merge Disk"). Q3 re-reads every visit for every discharge (about 300 billion comparisons at x4), so it cannot be answered at all on the clinical system.

**Correctness:** the three most serious problems are that the readmission definition counts things that are not readmissions, that every diagnosis code is written two ways (which splits the Q2 answer), and that provider department history before 1 July 2025 was never recorded.

All counts below come from `sql/00_profiling/profile_checks.sql` (checks P01 to P21). Output is saved in `measurements/profiling_sample.txt`, `profiling_x4.txt` and `profiling_x12.txt`. Unless stated, figures are from the original sample extract; the scaled copies show the same proportions (e.g. 1.01%, 4.50%, 0.240% at every size).

## Reconciliation

| Stage | Rows | Delta | Reason |
|---|---|---|---|
| Source CSV: encounters | 138,688 | | Sample extract as shipped |
| Loaded into clinical schema: encounters | 138,688 | 0 | `load.sql` copied every row |
| Source CSV: billing | 136,612 | | |
| Loaded into clinical schema: billing | 136,612 | 0 | |
| Billing rows that reach a visit (and so a specialty) | 136,301 | -311 | Bills pointing at a visit that does not exist (F-05) |
| Billing rows after removing exact duplicate copies | 135,881 | -420 | Same visit, amount and bill date (F-04) |
| Reporting layer: visits / bills | (to complete after the build) | | |

## Findings, ranked by risk

Ranking basis: how much the finding changes one of the four answers, multiplied by how many rows it touches, raised if a reader would be unlikely to notice it.

### F-01: The readmission definition counts things that are not readmissions — Severity: High

- **What it is:** "A discharge followed by a new encounter for the same patient within 30 days" includes outpatient visits, patients who died, planned returns, transfers and same-day returns, and does not say which specialty owns a readmission.
- **How I detected it:** P19 (readmission holes), P07 (discharge outcome by visit type), P06 (dates).
- **Scale (sample, 138,123 discharges):**
  - 80,676 (58%) of "discharges" are outpatient visits, which are not admissions.
  - 29,949 of 34,589 readmissions (87%) return to a different specialty from the one that discharged the patient.
  - 775 readmissions follow a discharge marked "expired" (the patient died), which is impossible.
  - 1,681 follow a discharge marked "planned readmission"; 2,038 follow a transfer; 1,363 are same-day returns only.
  - 5,611 discharges fall in the last 30 days of the data, so their outcome cannot be seen yet.
  - 565 visits have no discharge date and drop out of the count without any message.
- **Effect on the client's number:** the literal rule gives 25.0% (34,589 / 138,123). Each hole moves that figure, and the specialty attribution alone decides which specialty is penalised for 87% of readmissions.
- **What I did about it:** (to complete after the build) the reporting layer stores, per discharge, whether it was readmitted and why it might not count, so the rule can be changed in one place and the rate re-shown under each version.
- **Residual risk:** the choice of rule is a clinical and financial decision for Dr Mensah, not a technical one.

### F-02: Provider department history before 1 July 2025 was never recorded — Severity: High

- **What it is:** providers store only their current department. Visits record a department only from a system upgrade on 1 July 2025.
- **How I detected it:** P04 (department filled 0.0% every month to June 2025, 100.0% every month from July 2025), P18, P18b.
- **Scale:** 57,434 visits (Sept 2024 to June 2025) have no department. After the upgrade, 289 of 318 providers stay in one department that matches their current one; 29 providers moved (2 in one clean step, 27 with a period where both old and new departments appear). 3,649 post-upgrade visits (4.5%) were in a department other than the provider's current one.
- **Effect on the client's number:** any report of the past by department that uses the current department moves those visits to the wrong department.
- **What I did about it:** (to complete after the build) department history is rebuilt from the visits since July 2025 and tracked from now on.
- **Residual risk:** before July 2025 nothing can be confirmed; the exact day of each move is unknown, only a window.

### F-03: Every diagnosis code is written two ways — Severity: High

- **What it is:** the same code appears with and without the dot (for example `E11.9` and `E119`), because codes are typed by hand in more than one system.
- **How I detected it:** P14, P21.
- **Scale:** all 17 codes in use; 79.2% written with a dot.
- **Effect on the client's number:** the Q2 answer lists 555 diagnosis-procedure combinations, but there are only 300 real ones. The same combination appears twice with its count split, so the "most common combinations" list is wrong.
- **What I did about it:** (to complete after the build) codes are standardised (dot removed, upper case) before counting.
- **Residual risk:** low once standardised; a future third spelling would need the rule extended.

### F-04: Some visits are billed twice — Severity: Medium

- **What it is:** two identical bill lines (same visit, same amount, same bill date).
- **How I detected it:** P08, P08b, P20.
- **Scale:** 420 of the 421 visits with two bills are exact copies; 420 extra lines worth 872,820.60 (0.329% of all charges).
- **Effect on the client's number:** revenue by specialty is overstated by 0.33%.
- **What I did about it:** (to complete after the build) exact copies are counted once; the one two-bill visit with different amounts is kept as two charges.
- **Residual risk:** I cannot confirm with the billing team that these are errors rather than two genuine identical charges.

### F-05: Bills that point to a visit that does not exist — Severity: Medium

- **What it is:** no rule in the database stops a bill referring to a missing visit.
- **How I detected it:** P02, P03.
- **Scale:** 311 bills worth 636,177.56 (0.240% of all charges).
- **Effect on the client's number:** the revenue query drops this money silently, with no error.
- **What I did about it:** (to complete after the build) kept and reported under "Unknown specialty" so totals still match billing.
- **Residual risk:** the specialty of this money cannot be recovered.

### F-06: Specialty is stored twice and the two copies disagree — Severity: Medium

- **What it is:** each visit carries its own copy of the specialty, written by the front end, as well as the provider's specialty.
- **How I detected it:** P05, P05b, P05c.
- **Scale:** 1,397 visits (1.01%), spread over 314 of 318 providers and the whole two years, with no pattern in the pairs (for example Neurology on the visit, Oncology on the provider).
- **Effect on the client's number:** about 1% of visits, readmissions and revenue move between specialties depending on which copy is used.
- **What I did about it:** (to complete after the build) the provider's specialty is used, as the copy the front end did not write; the visit's copy is used only where the provider is unknown.
- **Residual risk:** if some visits were genuinely seen under another specialty, they are moved back to the provider's.

### F-07: Missing and impossible discharge dates — Severity: Medium

- **What it is:** visits never closed, and visits discharged before they were admitted.
- **How I detected it:** P06, P19.
- **Scale:** 565 never discharged (450 inpatient, 115 emergency); 180 discharged before admission; 1,123 visits overlap another visit of the same patient.
- **Effect on the client's number:** these discharges either vanish from the readmission rate or produce nonsense gaps.
- **What I did about it:** (to complete after the build) excluded from the readmission rate with a stated reason; still counted in visit volumes.
- **Residual risk:** small (under 1%).

### F-08: Possible duplicate patients — Severity: Low

- **What it is:** the same name and date of birth under two patient numbers.
- **How I detected it:** P12, P12b.
- **Scale:** 240 groups (481 records), 207 of them in the same city.
- **Effect on the client's number:** a return visit under the second number is not seen as a readmission; distinct patient counts are slightly high.
- **What I did about it:** (to complete after the build) not merged, because I cannot confirm they are the same person; listed for the records team.
- **Residual risk:** readmissions slightly understated.

### F-09: Visits and bills pointing to missing providers or patients — Severity: Low

- **What it is:** no rule in the database stops these.
- **How I detected it:** P02.
- **Scale:** 240 visits with an unknown provider, 95 with an unknown patient (under 0.2%).
- **Effect on the client's number:** small; these visits have no department history and may have no specialty.
- **What I did about it:** (to complete after the build) kept under "Unknown" rather than dropped.
- **Residual risk:** small.

### F-10: Negative charges and payments above the charge — Severity: Low

- **What it is:** charges below zero, and payments larger than the charge.
- **How I detected it:** P09, P09b.
- **Scale:** 141 negative charges (-297,981.30), none on a visit with a positive bill, so they are not refunds of an earlier bill; 436 payments above the charge.
- **Effect on the client's number:** revenue is net of 0.11% negatives.
- **What I did about it:** (to complete after the build) kept as recorded and flagged.
- **Residual risk:** if they are entry errors, revenue is slightly understated.

### F-11: Problems in fields none of the four questions use — Severity: Low

- **What it is:** 1,515 visits with two or three "primary" diagnoses (P15); 1,645 patients born after they registered, 24 with a future birth date and 70 born before 1900 (P13).
- **Effect on the client's number:** none of the four answers use these fields.
- **What I did about it:** nothing; reported for the data owners. Fixing them would be effort the four questions do not need.
- **Residual risk:** any future report on age or primary diagnosis would inherit them.

## Looked wrong, is not wrong

| Apparent problem | Why it looks wrong | Why it is actually fine |
|---|---|---|
| Department empty on every visit before July 2025 | Looks like 57,434 visits lost data | It is the system upgrade date: 0.0% filled every month before, 100.0% every month after (P04). Nothing was lost; it was never collected |
| Hospital name repeated on every department row | Breaks normalisation; copies can drift apart | Each hospital has exactly one spelling across its departments (P17). A deliberate shortcut that has not caused harm |
| Patient sex coded 10 different ways (F, f, Female, 2, ...) | Messy free text | None of the four questions use it (P11). Cleaning it would be effort with no effect on any answer |
| Bill month might differ from visit month | Revenue could land in the wrong month | Never happens in this extract: 0 bills in a different month from their visit (P10) |
| Almost every outpatient visit discharged the same day | Looks like a default value | Normal for outpatient care |
| 12 inactive providers with 5,229 visits | Inactive staff recording care | They left after treating patients; no visit is dated before any provider's hire date (P16) |

## Could not verify

- Whether the 420 duplicate bills are billing errors or two genuine identical charges.
- Whether the 240 duplicate patient groups are the same people.
- Whether negative charges are adjustments or entry errors.
- Which specialty copy is clinically right where the two disagree.
- The exact day each of the 29 providers moved department, and anything about departments before 1 July 2025.
- What "expired" means on 1,526 outpatient visits.
- The real readmission rate at larger sizes: our enlarged copies keep the same 40,520 patients, so each patient has more visits and the rate rises (25% sample, 49% at x4, 82% at x12). Rates are quoted from the sample.