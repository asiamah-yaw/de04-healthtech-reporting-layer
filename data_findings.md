# Data findings: HealthTech Analytics

## Summary

The clinical extract records care correctly one visit at a time, but it cannot answer leadership's four questions fast enough, and several of its answers would be wrong even if it could.

**Speed (lab server: 1 CPU, 1 GB memory, PostgreSQL 16.15, default settings; median of 5 warm runs after 1 cold run; full method in `measurement_report.md`):**

| Question | Default size (x4: 554,752 visits) | 3x the default (x12: 1,664,256 visits) |
|---|---|---|
| Q1 How busy is each specialty, by month | 3.0 s | 14.1 s |
| Q2 Which diagnoses and procedures go together | 4.8 s | 40.3 s |
| Q3 Readmission rate by specialty | did not finish in 10 minutes written the obvious way; 3.47 s written well | did not finish in 10 minutes written the obvious way; 14.02 s written well |
| Q4 Revenue by specialty, by month | 2.0 s | 6.0 s |

Q1 and Q2 slow down faster than the data grows (Q2: 8.4x slower for 3x the data), because their working space no longer fits in memory and spills to disk (plan: `measurements/plans/before_q2_dx_px_combinations_x12.txt`, "external merge Disk"). Q3 written the obvious way re-reads every visit for every discharge (about 300 billion comparisons at x4) and never finishes. Written well (one pass with a window function, `sql/01_before/q3b_readmission_rate_window.sql`), it takes 3.47 s at x4 and 14.02 s at x12, misses the 2-second target at both sizes, and still reads every visit on the system bedside care depends on. The reporting layer answers all four in about 2 ms at both sizes.

**Correctness:** the three most serious problems are that the readmission definition counts things that are not readmissions, that provider department history before 1 July 2025 was never recorded, and that every diagnosis code is written two ways (which splits the Q2 answer).

All counts come from `sql/00_profiling/profile_checks.sql` (checks P01 to P21; P22 in `p22_procedure_provider.sql`), saved in `measurements/profiling_sample.txt`, `profiling_x4.txt`, `profiling_x12.txt` and `profiling_p22_sample.txt`. The answers to the four questions, before and after, are saved in `measurements/answers/`, including the well-written readmission before-answer, `before_q3b_readmission_rate_window_sample.txt`. Money is in the billing system's own currency, which the extract does not name, and is not adjusted for inflation. Unless stated, figures are from the original sample extract; the scaled copies show the same proportions at every size (e.g. 1.01%, 4.50%, 0.240%).

## Reconciliation

| Stage | Rows | Delta | Reason |
|---|---|---|---|
| Source CSV: encounters (sample) | 138,688 | | Extract as shipped |
| Loaded into clinical schema: encounters (sample) | 138,688 | 0 | `load.sql` copied every row |
| Scaled to default size x4: encounters | 554,752 | x4 | `scale_up.py` (see measurement report caveats) |
| Reporting layer `fact_encounter` (x4) | 554,752 | 0 | Every visit kept, including 960 with an unknown provider and 380 with an unknown patient, under "Unknown" (test T01, T10) |
| Source CSV: billing (sample) | 136,612 | | |
| Loaded into clinical schema: billing (sample) | 136,612 | 0 | |
| Scaled x4: billing | 546,448 | x4 | |
| Reporting layer `fact_billing` (x4) | 544,768 | -1,680 | Exact duplicate bill lines counted once (F-04); the 1,244 bills with no visit are kept under "Unknown" specialty (F-05) (test T02) |
| Revenue: clinical billing (x4) | 1,061,096,828.04 | | Sum of all charges |
| Revenue: reporting layer (x4) | 1,057,605,545.64 | -3,491,282.40 | Exactly the value of the duplicate lines (test T03; health check line 6) |
| Q3 discharges: clinical visits with a discharge date (x4) | 552,492 | | |
| Q3 discharges in the layer's summary (x4) | 552,492 | 0 | 2,260 visits never discharged are excluded, as in the literal rule (test T07) |
| Q3 readmissions: before answer (well written) / layer, literal rule (sample) | 34,589 / 34,589 | 0 | Same rule, same count; each specialty's figures differ slightly (under 1% per specialty, e.g. General Surgery 7,481 / 7,438 discharges) because the before-queries use the specialty copy stored on the visit and the layer uses the provider's (F-06) |
| Q1 and Q4: before answers / layer (sample) | | 1.01% of visits counted under a different specialty | Same reason (F-06): the before-queries use the visit's specialty copy, the layer the provider's |
| Q2 combinations: before answer / layer (sample) | 555 / 300 | -255 | Same combination split by two code spellings in the before answer (F-03); `measurements/answers/before_q2_dx_px_combinations_sample.txt` vs `after_q2_dx_px_combinations_sample.txt` |

## Findings, ranked by risk

Ranking basis: how much the finding changes one of the four answers, multiplied by how many rows it touches, raised if a reader would be unlikely to notice it.

### F-01: The readmission definition counts things that are not readmissions (Severity: High)

- **What it is:** "A discharge followed by a new encounter for the same patient within 30 days" includes outpatient visits, patients who died, planned returns, transfers and same-day returns, and does not say which specialty owns a readmission.
- **How I detected it:** P19 (readmission holes), P07 (discharge outcome by visit type), P06 (dates).
- **Scale (sample, 138,123 discharges):**
  - 80,676 (58%) of "discharges" are outpatient visits, which are not admissions.
  - 29,949 of 34,589 readmissions (87%) return to a different specialty from the one that discharged the patient.
  - 775 readmissions follow a discharge marked "expired" (the patient died), which is impossible.
  - 1,681 follow a discharge marked "planned readmission"; 2,038 follow a transfer; 1,363 are same-day returns only.
  - 5,611 discharges fall in the last 30 days of the data, so their outcome cannot be seen yet.
  - 565 visits have no discharge date and drop out of the count without any message.
- **Effect on the client's number:** the literal rule gives 25.0% (34,589 / 138,123). Excluding outpatient and emergency visits, deaths, planned returns, transfers and the last 30 days, and counting only a new inpatient admission 1 to 30 days later, gives 6.0% (1,429 / 23,931). The specialty that owns a readmission is undecided for 87% of them. The rule also changes which specialty looks worst: Oncology under the literal rule (27.85%), General Surgery (6.67%) and Orthopaedics (6.56%) under the adjusted one, with Oncology fourth (`measurements/answers/after_q3_readmission_rate_sample.txt`).
- **What I did about it:** the layer stores, per visit, the days to the patient's next visit, the literal readmission flag, and whether the visit counts under the adjusted rule. Q3 shows both rates side by side per specialty. The rule lives in one place in `02_refresh.sql`; changing it is one expression and a re-run. Readmissions are attributed to the discharging specialty.
- **Residual risk:** the choice of rule is a clinical and financial decision for Dr Mensah. Until she makes it, the penalty figure is uncertain by a factor of about four.

### F-02: Provider department history before 1 July 2025 was never recorded (Severity: High)

- **What it is:** providers store only their current department. Visits record a department only from a system upgrade on 1 July 2025.
- **How I detected it:** P04 (department filled 0.0% every month to June 2025, 100.0% every month from July 2025), P18, P18b.
- **Scale:** 57,434 visits (Sept 2024 to June 2025) have no department. After the upgrade, 289 of 318 providers stay in one department that matches their current one; 29 providers moved (2 in one clean step, 27 with a period where both old and new departments appear). 3,649 post-upgrade visits (4.5%) were in a department other than the provider's current one.
- **Effect on the client's number:** any report of the past by department that uses the current department moves those visits to the wrong department.
- **What I did about it:** `dim_provider` is a Type 2 history (ADR-004), back-filled from the visits: 289 providers high confidence, 29 movers medium confidence (move placed after the last visit in the old department), everyone before July 2025 low confidence. After the upgrade, each visit uses its own recorded department. From now on every refresh records department changes.
- **Residual risk:** before July 2025 nothing can be confirmed; the exact day of each move is unknown; a future move is dated to the refresh that notices it (at most a day late).

### F-03: Every diagnosis code is written two ways (Severity: High)

- **What it is:** the same code appears with and without the dot (for example `E11.9` and `E119`), because codes are typed by hand in more than one system.
- **How I detected it:** P14, P21.
- **Scale:** all 17 codes in use; 79.2% written with a dot.
- **Effect on the client's number:** the Q2 answer on the clinical schema lists 555 diagnosis-procedure combinations, but there are only 300 real ones. The same combination appears twice with its count split, so the "most common combinations" list is wrong.
- **What I did about it:** codes are standardised (dot removed, upper case) before counting; Q2 now returns the 300 real combinations, and the counts match a direct count from the clinical tables (test T05).
- **Residual risk:** low; a future third spelling would need the one rule extended.

### F-04: Some visits are billed twice (Severity: Medium)

- **What it is:** two identical bill lines (same visit, same amount, same bill date).
- **How I detected it:** P08, P08b, P20.
- **Scale:** 420 of the 421 visits with two bills are exact copies; 420 extra lines worth 872,820.60 (0.329% of all charges).
- **Effect on the client's number:** revenue by specialty is overstated by 0.33%.
- **What I did about it:** exact copies are counted once in `fact_billing`; the one two-bill visit with different amounts is kept as two charges. Layer revenue equals clinical revenue minus exactly this amount (test T03).
- **Residual risk:** I cannot confirm with the billing team that these are errors rather than two genuine identical charges.

### F-05: Bills that point to a visit that does not exist (Severity: Medium)

- **What it is:** no rule in the database stops a bill referring to a missing visit.
- **How I detected it:** P02, P03.
- **Scale:** 311 bills worth 636,177.56 (0.240% of all charges).
- **Effect on the client's number:** the revenue query on the clinical schema drops this money silently.
- **What I did about it:** kept in `fact_billing` under "Unknown" specialty, so revenue totals still match billing.
- **Residual risk:** the specialty of this money cannot be recovered.

### F-06: Specialty is stored twice and the two copies disagree (Severity: Medium)

- **What it is:** each visit carries its own copy of the specialty, written by the front end, as well as the provider's specialty.
- **How I detected it:** P05, P05b, P05c.
- **Scale:** 1,397 visits (1.01%), spread over 314 of 318 providers and the whole two years, with no pattern in the pairs (for example Neurology on the visit, Oncology on the provider).
- **Effect on the client's number:** about 1% of visits, readmissions and revenue move between specialties depending on which copy is used.
- **What I did about it:** the layer uses the provider's specialty, the copy the front end did not write; the visit's copy is used only where the provider is unknown.
- **Residual risk:** if some visits were genuinely seen under another specialty, they are counted under the provider's.

### F-07: Missing and impossible discharge dates (Severity: Medium)

- **What it is:** visits never closed, and visits discharged before they were admitted.
- **How I detected it:** P06, P19.
- **Scale:** 565 never discharged (450 inpatient, 115 emergency); 180 discharged before admission; 1,123 visits overlap another visit of the same patient.
- **Effect on the client's number:** these discharges either vanish from the readmission rate or produce nonsense gaps.
- **What I did about it:** marked `valid_discharge = false` and excluded from the adjusted readmission rate; never-discharged visits are excluded from both rates (they have no discharge to count from); all are still counted in visit volumes.
- **Residual risk:** small (under 1%).

### F-08: Possible duplicate patients (Severity: Low)

- **What it is:** the same name and date of birth under two patient numbers.
- **How I detected it:** P12, P12b.
- **Scale:** 240 groups (481 records), 207 of them in the same city.
- **Effect on the client's number:** a return visit under the second number is not seen as a readmission; distinct patient counts are slightly high.
- **What I did about it:** not merged, because I cannot confirm they are the same person; flagged as `possible_duplicate` in `dim_patient` for the records team.
- **Residual risk:** readmissions slightly understated.

### F-09: Visits pointing to missing providers or patients (Severity: Low)

- **What it is:** no rule in the database stops these.
- **How I detected it:** P02.
- **Scale:** 240 visits with an unknown provider, 95 with an unknown patient (under 0.2%).
- **Effect on the client's number:** small; these visits have no department history.
- **What I did about it:** kept under "Unknown" rather than dropped (test T10).
- **Residual risk:** small.

### F-10: Negative charges and payments above the charge (Severity: Low)

- **What it is:** charges below zero, and payments larger than the charge.
- **How I detected it:** P09, P09b.
- **Scale:** 141 negative charges (-297,981.30), none on a visit with a positive bill, so they are not refunds of an earlier bill; 436 payments above the charge.
- **Effect on the client's number:** revenue is net of 0.11% negatives.
- **What I did about it:** kept as recorded; listed under Could not verify.
- **Residual risk:** if they are entry errors, revenue is slightly understated.

### F-11: Problems in fields none of the four questions use (Severity: Low)

- **What it is:** 1,515 visits with two or three "primary" diagnoses (P15); 1,645 patients born after they registered, 24 with a future birth date and 70 born before 1900 (P13).
- **Effect on the client's number:** none of the four answers use these fields.
- **What I did about it:** nothing; reported for the data owners. Fixing them would be effort the four questions do not need.
- **Residual risk:** any future report on age or primary diagnosis would inherit them.

## Looked wrong, is not wrong

| Apparent problem | Why it looks wrong | Why it is actually fine |
|---|---|---|
| Department empty on every visit before July 2025 | Looks like 57,434 visits lost data | It is the system upgrade date: 0.0% filled every month before, 100.0% every month after (P04). Nothing was lost; it was never collected |
| Hospital name repeated on every department row | Breaks normalisation; copies can drift apart | Each hospital has exactly one spelling across its departments (P17). A deliberate shortcut that has not caused harm |
| Patient sex coded 10 different ways (F, f, Female, 2, ...) | Messy free text | None of the four questions use it (P11). Standardised to F / M / U in the layer at no cost, but not worth more effort |
| Bill month might differ from visit month | Revenue could land in the wrong month | Never happens in this extract: 0 bills in a different month from their visit (P10) |
| Almost every outpatient visit discharged the same day | Looks like a default value | Normal for outpatient care |
| 12 inactive providers with 5,229 visits | Inactive staff recording care | They left after treating patients; no visit is dated before any provider's hire date (P16) |
| 208 procedures performed by a different provider from the one on the visit | Looks like a mismatch | Normal: a procedure (an X-ray, a scan) is often done by someone other than the doctor who saw the patient. Only 0.16% of procedures, every one by a real provider (P22); none of the four questions depends on it |
| No foreign keys in the clinical schema | Looks like a design fault | Only a fault where bad rows actually got in: 0 broken links for diagnoses, procedures and providers' departments (P02). The broken ones are listed above |

## Could not verify

- Whether the 420 duplicate bills are billing errors or two genuine identical charges.
- Whether the 240 duplicate patient groups are the same people.
- Whether negative charges are adjustments or entry errors.
- Which specialty copy is clinically right where the two disagree.
- The exact day each of the 29 providers moved department, and anything about departments before 1 July 2025.
- What "expired" means on 1,526 outpatient visits.
- The real readmission rate at larger sizes: the enlarged copies keep the same 40,520 patients, so each patient has more visits and the rate rises (25% sample, 49% at x4, 82% at x12). Rates are quoted from the sample.