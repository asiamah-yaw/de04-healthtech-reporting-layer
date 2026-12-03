# Memo to Efua

**From:** Yaw Asiamah
**Date:** 3 December 2026
**Subject:** Your four reports now answer instantly; the readmission rule needs your decision

## What I found

- **Speed.** On the clinical system as it is, the readmission report did not finish within 10 minutes; the other three took 2 to 40 seconds, and two of them slowed down faster than the data grew.
- **The readmission rule is not ready for the penalty.** Taken literally, 58% of "discharges" are outpatient visits, 775 "readmissions" follow a patient recorded as having died, and planned returns and transfers count as failures. The literal rate is 25%; counting only unplanned inpatient returns it is 6%. The rule also changes who looks worst: Oncology under the literal rule, General Surgery under the stricter one.
- **The combinations report was wrong:** codes typed two ways made 300 real combinations look like 555.
- **Revenue was slightly off both ways:** 420 visits billed twice (0.33% too high); 311 bills linked to no visit silently dropped (0.24%).
- **Department history before July 2025 was never recorded.** Since then, 289 of 318 doctors stayed in one department (confirmed) and 29 moved (known to within weeks). Before July 2025 it is an assumption.

## What I built

| What you asked for | Status | Evidence |
|---|---|---|
| All four reports, fast enough mid-meeting | Done: about 2 thousandths of a second each | `measurement_report.md` |
| Still fast at next year's growth | Same speed at three times today's data | `measurement_report.md` |
| Clinical system untouched | Nothing added or changed, checked automatically | `sql/tests/` |
| Department history, and how much of the past is recoverable | Done, with a confidence level on every period | `decisions/ADR-004` |
| Documented refresh, not a black box | Nightly at 02:00, 1 to 2 minutes, plain steps and a diagram, safe to re-run | `docs/refresh.md` |
| Extra | A daily check that last night's refresh worked and still matches the clinical system | `improvement.md` |

## What I recommend

1. **Choose the readmission rule before the penalty year starts:** which visits count, which specialty owns a return, and whether deaths, planned returns and transfers are excluded. Both versions are already shown; switching is a one-line change.
2. **Ask billing** whether the 420 duplicate bills are errors, and **records** to review 240 possible duplicate patients.
3. **Have one person on your team** read the daily check each morning and learn to re-run the refresh.
4. **Do not add speed-up shortcuts to the clinical system or move it to a different kind of database.** I tested the shortcuts on a copy: they help only the readmission report and add work to every record saved at the bedside.

## What I could not stand behind

- The 2-second target is mine; I found no official figure.
- Departments before July 2025, and the exact day any doctor moved.
- Whether the duplicate bills, duplicate patients and negative charges are errors.
- Readmission rates at larger volumes: my enlarged test data gives each patient more visits, so rates are quoted from the original extract.