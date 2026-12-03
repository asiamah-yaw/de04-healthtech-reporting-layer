# ADR-002: Diagnoses and procedures hang off the visit through two bridge tables, and Q2 counts visits, never money

- **Status:** Accepted
- **Date:** 2026-12-03
- **Decision owner:** Yaw Asiamah

## Context

One visit has many diagnoses and many procedures. Joining them directly multiplies rows: on the clinical schema at 3x, 3.07 million diagnoses joined to 1.52 million procedures produced 2.84 million pair rows to answer a question with 555 combinations, and spilled to disk (`measurements/plans/before_q2_dx_px_combinations_x12.txt`). Any money summed through that join would be counted once per pair. Diagnosis codes are also written two ways (`E11.9` and `E119`, check P14), which split the before answer into 555 combinations when there are only 300 (P21).

## Decision

Each visit's diagnoses and procedures are held in `bridge_encounter_diagnosis` and `bridge_encounter_procedure` (one row per visit and code, duplicates removed, codes standardised). Q2 is answered as a count of distinct visits per diagnosis and procedure pair, pre-computed into `agg_dx_px_combination`. Revenue never passes through a bridge.

## Alternatives considered

### Alternative A: keep only the primary diagnosis

- **How it would work:** one diagnosis column on `fact_encounter`.
- **Why it is attractive:** no many-to-many at all.
- **Why rejected:** throws away the question Dr Mensah asked; and 1,515 visits have two or three "primary" diagnoses anyway (P15).

### Alternative B: weighted bridge (split each visit's money across its diagnoses)

- **How it would work:** each bridge row carries a fraction summing to 1 per visit.
- **Why it is attractive:** would allow "revenue by diagnosis".
- **Why rejected:** every weight is a business decision nobody has made; a number whose meaning only I know should not reach a board.

### Alternative C: finer fact grain (visit x diagnosis x procedure)

- **Why rejected:** multiplies every visit and charge; see ADR-001.

## Consequences

- **What this buys:** a correct Q2 (300 real combinations, counts reconcile with a direct count from the clinical tables, test T05) in about 2 ms; diagnosis and procedure filters available for new questions.
- **What this costs:** two more tables; anyone writing a new report must not sum money through a bridge (written in the table comments and in `docs/layer_explained.md`).
- **What it costs the client if I am wrong:** "together" means recorded on the same visit, not that one treated the other; if read as cause and effect, the list would mislead. This limit is stated next to the answer.
- **What would make me revisit this:** the clinical system starting to link procedures to the diagnosis they treat.

## What this survives

- A new spelling of a code: extend the one standardising rule in the refresh.
- 3x data: Q2 answer time unchanged (2.2 ms at x4, 2.3 ms at x12).