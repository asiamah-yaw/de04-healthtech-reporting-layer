# ADR-003: The four answers are pre-computed during the nightly refresh, at exactly the grain each question asks

- **Status:** Accepted
- **Date:** 2026-12-03
- **Decision owner:** Yaw Asiamah

## Context

Even on a star schema, the questions would still read 0.5 to 1.7 million visit rows on a one-CPU, 1 GB server, and readmission has to compare each discharge with the patient's next visit. The brief wants answers "fast enough to pull up mid-meeting". Two things do not add up: distinct patients (a patient seen in January and February is one patient for both months together, but counted in each month) and rates (20% + 30% is not 50%).

## Decision

The refresh builds four summary tables from the facts, inside the same transaction: `agg_specialty_month` (Q1), `agg_dx_px_combination` (Q2), `agg_readmission_month` (Q3) and `agg_revenue_month` (Q4). Distinct patients are stored only at specialty x month x visit type. Readmission is stored as counts (discharges and readmissions, under both the literal and the adjusted rule), and rates are divided at query time. The per-visit readmission result (`readmitted_30d`, `days_to_next_admission`, exclusion flags) is stored on `fact_encounter` so the rule can be changed and re-summed without re-searching visits.

## Alternatives considered

### Alternative A: answer everything from the fact table at query time

- **How it would work:** the four questions query `fact_encounter` and `fact_billing` directly.
- **Why it is attractive:** nothing extra to keep in step.
- **Why rejected:** measured (`sql/08_facts_direct/`, `measurement_report.md`). Straight from the fact tables the four questions take 2.04 s, 1.89 s, 403 ms and 387 ms at x4, and 11.27 s, 16.94 s, 1.44 s and 1.25 s at x12. Q1 and Q2 need the summary tables to stay under 2 seconds at x12 (Q1 already misses at x4). Q3 and Q4 would stay under 2 seconds without them, but still grow with the data; they are summarised too for consistency: one pattern, one refresh, and answers that do not grow with the data.

### Alternative B: materialised views

- **How it would work:** the same summaries as materialised views refreshed after the load.
- **Why it is attractive:** less code.
- **Why rejected:** a plain refresh locks readers for the whole rebuild, and the non-blocking version needs a unique index and is slower. Rebuilding plain tables inside the load's own transaction gives readers the old or the new numbers, never a wait.

### Alternative C: add indexes to the clinical tables instead

- **Why rejected:** measured (`measurement_report.md`): the obvious Q3 drops to 4 to 15 s, but the well-written Q3 with no indexes at all is faster (3.47 s / 14.02 s), so the indexes fix a badly written query rather than the schema. Q1, Q2 and Q4 do not improve, and it adds 67 to 201 MB of indexes to the bedside system, which the brief rules out.

## Consequences

- **What this buys:** all four answers in about 2 ms (cold under 30 ms) at both sizes; answers no longer grow with the data.
- **What this costs:** the work moves into the nightly refresh (57 s at x4, 2 min 15 s at x12; 1 min 10 s and 2 min 54 s after the review changes), and answers are as fresh as the last refresh (up to one day old).
- **What it costs the client if I am wrong:** a summary that disagrees with its facts would show a wrong number quickly. Tests T04 to T07 compare them with the facts; the refresh health check reconciles revenue from the summary table with what the clinical system held at every refresh.
- **What would make me revisit this:** a need for same-day figures, or questions that the summaries' grains cannot serve (they would then go to the fact tables, which still exist).

## What this survives

- A change to the readmission rule: change one expression in the refresh, re-run; the summaries rebuild.
- "Revenue by quarter": sum `agg_revenue_month` by quarter (money adds up). "Distinct patients by quarter": must come from `fact_encounter`, as documented.