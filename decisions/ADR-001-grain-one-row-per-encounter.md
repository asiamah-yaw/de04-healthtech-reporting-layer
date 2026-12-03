# ADR-001: The central fact table holds one row per encounter, with money in its own fact table

- **Status:** Accepted
- **Date:** 2026-12-03
- **Decision owner:** Yaw Asiamah

## Context

The reporting layer has to answer four questions that pull in different directions: visit volumes and distinct patients per specialty and month (Q1), diagnosis and procedure combinations (Q2), readmissions, which follow one patient from one visit to the next (Q3), and revenue from billing (Q4). Everything downstream (load, summaries, reports) is built on what one row of the central table means, and changing it later means rewriting all of them. Billing does not join to specialty directly, and one visit has 0, 1 or 2 bills (2,806 / 135,463 / 419 in the sample, check P08); 311 bills have no visit at all (P02).

## Decision

One row of `fact_encounter` is one patient visit (encounter). Bills live in a second fact table, `fact_billing`, at one row per distinct bill, sharing the same date and specialty dimensions so revenue and visit volumes line up.

## Alternatives considered

### Alternative A: one row per specialty per month (a summary as the central table)

- **How it would work:** load monthly counts and revenue straight from the clinical tables.
- **Why it is attractive:** tiny and instant.
- **Why rejected:** it can never answer anything below a month or across specialties, distinct patients cannot be added across its rows, and readmission needs the individual visits. A coarse grain absorbs a new question only by rebuilding.

### Alternative B: one row per encounter per diagnosis (finer grain)

- **How it would work:** one row for each diagnosis on each visit, with the charge on every row.
- **Why it is attractive:** answers Q2 directly.
- **Why rejected:** an encounter with four diagnoses would carry its charge four times; every visit count and revenue total would need correcting. The many-to-many is handled by a bridge instead (ADR-002).

### Alternative C: one row per encounter with the bill amount summed onto it

- **How it would work:** add a `charge_amount` column to `fact_encounter`.
- **Why it is attractive:** one fact table instead of two.
- **Why rejected:** the 311 bills with no visit would have nowhere to go and would vanish from revenue, and the bill date would be lost.

## Consequences

- **What this buys:** every question can be answered from the visits, and new questions (by visit type, by department, by month or quarter) are a new query, not a rebuild. Totals reconcile to the source (tests T01 to T07).
- **What this costs:** the fact table is as long as the visit table (1.66 million rows at 3x), so the four questions are pre-computed from it (ADR-003).
- **What it costs the client if I am wrong:** if a future question needs something below a visit (which procedure treated which diagnosis), the layer cannot answer it, because the source does not record it either.
- **What would make me revisit this:** a question about individual diagnoses or bill lines that the bridges and `fact_billing` cannot serve.

## What this survives

- 3x the data: refresh 2 min 15 s, every answer about 2 ms (measurement report).
- A change request such as "visits by department by quarter": a new query on `fact_encounter` joined to `dim_department` and `dim_date`; no table changes.
- Running the refresh twice: identical results (test fingerprint).