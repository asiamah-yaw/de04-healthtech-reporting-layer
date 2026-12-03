# The reporting layer, explained for a smart non-DBA

## The idea in one paragraph

The clinical system is built like a till: excellent at recording one visit at a time, poor at adding up two years of visits. Asking it "how busy was Cardiology each month?" made it read every visit, every time, on the same system nurses and doctors depend on. The reporting layer is a separate set of tables, refreshed every night, that does the adding up once and keeps the answers ready. Reports read the ready answers; the clinical system is only read, at night, and never changed.

## How the four answers are now produced

| Question | Before | Now |
|---|---|---|
| **Q1. How busy is each specialty, month by month?** | Count every visit and every distinct patient on every request: 3 s today, 14 s at 3x | The nightly refresh stores one row per specialty, month and visit type with the visit count and the number of different patients. The report reads about 860 rows: 3 thousandths of a second at both sizes. Distinct patients are stored only at this level, because the same patient seen in two months must not be counted twice in a two-month total |
| **Q2. Which diagnoses and procedures go together?** | Pair every diagnosis with every procedure on each visit (2.8 million pairs at 3x), sorted on disk: 5 s today, 40 s at 3x, and wrong, because codes typed two ways split combinations | Codes are standardised (`E11.9` = `E119`), each visit's diagnoses and procedures are kept in two lists, and the refresh counts visits per pair once. 300 real combinations, read in 2 thousandths of a second. "Together" means on the same visit, not that one treated the other |
| **Q3. Which specialties keep readmitting patients?** | Written the obvious way (search every visit for each discharge's return) it did not finish in 10 minutes. Written well, it takes 3.47 s today and 14.02 s at 3x, reading every visit on the clinical system each time | During the refresh, each discharge looks up the same patient's next visit directly (like a filing cabinet sorted by patient). The result is stored on the visit, then counted per specialty and month. The report shows two rates side by side: the brief's literal rule and an adjusted one (inpatient only, excluding deaths, planned returns, transfers and the last 30 days). 2 thousandths of a second |
| **Q4. Where does the money come from?** | Add up bills joined to visits on every request: 2 s today, 6 s at 3x; duplicate bills counted twice, unlinked bills silently lost | Each bill is stored once (exact duplicates removed) with its visit's specialty; bills with no visit appear as "Unknown" so totals still match billing. Monthly totals are stored; the report reads them in 2 thousandths of a second |

## The parts, in plain words

- **Visits table (`fact_encounter`)**: one row per patient visit. This is the "grain", the one sentence everything rests on.
- **Bills table (`fact_billing`)**: one row per bill, kept separate because a visit can have no bill or two.
- **Description tables (`dim_...`)**: specialties, departments, patients, dates, diagnosis and procedure codes. Reports group by these.
- **Provider history (`dim_provider`)**: one row per *period* a doctor spent in a department, each with a confidence level, so a report about last March shows where the doctor was last March.
- **Two lists per visit (bridges)**: its diagnoses and its procedures. Never used to add up money, because a visit appears once per diagnosis.
- **Four ready-answer tables**: one per question, rebuilt every night.
- **Refresh log and health check**: a record of every refresh and a one-line check that it worked and still matches the clinical system at the last refresh, plus a morning alert that tells the team if it did not.

## What it costs

About one minute of work each night at today's volume (about three minutes at three times it), one more set of tables to keep, and someone on the team who knows how to re-run the refresh (it is safe to re-run). Answers are as fresh as last night.

## How you can check it yourself

- `SELECT * FROM reporting.refresh_health;` says whether last night's refresh worked and whether visits, bills and revenue match what the clinical system held at that refresh. It never reads the clinical system itself, so it is safe to look at any time of day.
- `sql/tests/01_layer_checks.sql` prints PASS or FAIL for 13 checks, including that the clinical system has not been changed.