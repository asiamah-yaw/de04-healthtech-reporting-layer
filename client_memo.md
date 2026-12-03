# Memo to Efua

**From:** Yaw Asiamah
**Date:** 3 December 2026
**Subject:** Your four reports now answer instantly; the readmission rule needs your decision

## What has changed for you

All four reports now answer in about 2 thousandths of a second, at today's volume and at three times it. Before, they took 2 to 5 seconds today, and up to 40 seconds at three times today's volume. Readmission never finished when worked out the obvious way; even worked out well, it takes 3.5 seconds today and 14 seconds at three times today's volume, on the system nurses and doctors use.

## What I found

- **The readmission rule is not ready for the penalty.** Taken literally, 58% of "discharges" are outpatient visits, 775 "readmissions" follow a recorded death, and planned returns and transfers count as failures. The literal rate is 25%; counting only unplanned inpatient returns, 6%. The rule also changes who looks worst: Oncology under the literal rule, General Surgery under the stricter one.
- **The combinations report was wrong:** codes typed two ways made 300 real combinations look like 555.
- **Revenue was slightly off both ways:** visits billed twice made it 0.33% too high, and bills linked to no visit were silently dropped (0.24%).

## What it costs you

- One to three minutes of work each night.
- **Reports show figures up to last night, not today.** Bear this in mind before quoting a number in a meeting.
- One person on your team who can re-run the nightly update. They do not have to remember to check: by 06:30 each morning the system tells them if last night's update failed or did not run.
- **Not a black box:** the nightly update is written down step by step, with a one-page diagram and the reason for each choice, so anyone on your team can follow and run it, not one analyst alone.

## What I did not do, and why

- **Nothing was added to or changed in the clinical system.** This is checked automatically, including that no clinical record changed during the nightly update, so nothing I built can slow bedside care.
- **No speed-up shortcuts were added to it.** Tested on a copy, they help only readmission, and a well-written report without them is faster still.
- **It was not moved to a different kind of database.** Your questions cut across patients, visits and bills, which the current system handles well.

## What you can and cannot rely on

- **Department history from now on is done:** every change is recorded each night, dated to within a day, so reports about the past show where a doctor was then.
- **Department history before now:** high confidence for 289 of 318 doctors since July 2025; medium for the 29 who moved (known to within weeks); low before July 2025, where it is an assumption covering 57,434 visits in the extract. The exact day of any move is unknown.
- The 2-second target is mine; I found no official figure.
- Billing and records need to confirm whether the duplicate bills, duplicate patients and negative charges are errors.
- Readmission rates are quoted from the original extract, because my enlarged test data gives each patient more visits.

## What I recommend

1. **Choose the readmission rule before the penalty year starts:** which visits count, which specialty owns a return, and whether deaths, planned returns and transfers are excluded. Both are shown; switching is a small change.
2. **Ask billing** whether the 420 duplicate bills are errors, and **records** to review 240 possible duplicate patients.
3. **Name one person** to act on the morning alert.
4. **Add no shortcuts to the clinical system and do not move it.**

The evidence for every figure is in the project folder and available on request.
