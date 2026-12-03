# Memo to Efua

**From:** Yaw Asiamah
**Date:** 3 December 2026
**Subject:** Your four reports now answer instantly; three numbers need your decision

## What I found

- **Speed.** On the clinical system as it is, the readmission report could not finish within 10 minutes; the other three took 2 to 40 seconds and slowed down faster than the data grew. That load is why analysts were blocked during the day.
- **The readmission definition counts things that are not readmissions.** 58% of "discharges" are outpatient visits; 775 follow a patient recorded as having died; some are planned returns, transfers or same-day returns; and 87% of readmissions return to a different specialty, so which specialty is "penalised" is a choice nobody has made. Taken literally the rate is 25%; counting only unplanned inpatient returns it is 6%.
- **The combinations report was wrong.** Diagnosis codes are typed two ways, so it listed 555 combinations when there are 300.
- **Revenue was off by small amounts both ways:** 420 visits billed twice (0.33% too high) and 311 bills linked to no visit dropped silently (0.24%).
- **Department history before July 2025 was never recorded.** Since then: 289 of 318 doctors stayed in one department (confirmed), 29 moved (known to within a few weeks). Before July 2025: assumed, low confidence.

## What I built

| What you asked for | Status | Evidence |
|---|---|---|
| Specialty activity by month and visit type, instantly | Done: 3 thousandths of a second | `measurement_report.md` |
| Common diagnosis and procedure combinations | Done, corrected to 300 | `data_findings.md` F-03 |
| Readmission rates by specialty, and the holes in the definition | Done, both versions shown side by side | `data_findings.md` F-01 |
| Revenue by specialty by month | Done, duplicates removed, unlinked bills shown separately | tests, `measurements/` |
| Still fast at next year's growth | Same speed at three times today's data | `measurement_report.md` |
| Clinical system untouched | Nothing added or changed; checked automatically | `sql/tests/` |
| Department history from now on, and how much of the past is recoverable | Done, with a confidence level on every period | `decisions/ADR-004` |
| Refreshed on a documented schedule, not a black box | Nightly at 02:00, about 1 minute today and 2 minutes at three times the data; plain, commented steps and a diagram; safe to re-run | `docs/refresh.md` |
| Something extra | A one-line health check that says whether last night's refresh worked and whether the numbers still match the clinical system | `improvement.md` |

## What I recommend

1. **Decide the readmission rule before the penalty year starts**: which visits count, which specialty owns a readmission, and whether deaths, planned returns and transfers are excluded. The report already shows both versions; changing the rule is one line and a re-run.
2. **Ask the billing team** whether the 420 duplicate bills are errors, and ask records to review the 240 possible duplicate patients.
3. **Have someone check the health check each morning** (or have it run before the first meeting). One person on your team should be shown how to re-run the refresh; it is safe to run again.
4. **Do not add speed-up shortcuts to the clinical system itself, and do not move it to a different kind of database.** I tested the shortcuts on a copy: they help the readmission report only, leave the other three slow, and add extra work every time a visit or bill is saved at the bedside.

## What I could not stand behind

- The 2-second speed target is mine; I did not find your official figure.
- Department history before July 2025, and the exact day any doctor moved.
- Whether duplicate bills, duplicate patients and negative charges are errors or genuine.
- Readmission rates at larger volumes: my enlarged test data gives each patient more visits, so I quote rates from the original extract only.