# ADR-004: Provider department history is a Type 2 dimension, back-filled from visits since the July 2025 upgrade, with a confidence level on every version

- **Status:** Accepted
- **Date:** 2026-12-03
- **Decision owner:** Yaw Asiamah

## Context

Compliance requires that reports about the past show where a provider was at the time. The clinical system stores only each provider's current department. Visits record their own department only from a system upgrade on 1 July 2025: 0.0% filled every month before, 100.0% every month after (check P04). The clinical database cannot be changed, so no trigger or change log can be added there.

## Decision

`dim_provider` keeps one row per version of a provider (`valid_from`, `valid_to`, `is_current`, `history_source`, `confidence`). A one-time back-fill (`sql/03_load/01_backfill_provider_history.sql`) rebuilds history from the visits; from then on, every refresh compares each provider's current department with their current version, closes it and opens a new one when they differ. Visits point at the version valid on their admission date. After the upgrade, a visit's department is taken from the visit itself (`department_source = recorded`); before it, from the provider's version (`inferred`).

## How much history is recoverable (the recoverability answer)

**Partially recoverable.** Evidence: P18 and the back-fill output, identical at x4 and x12.

| Period / group | Providers | What can be said | Confidence |
|---|---|---|---|
| 1 Jul 2025 onwards, one department throughout | 289 of 318 | Department confirmed by every visit (about 255 visits each in the sample) | High |
| 1 Jul 2025 onwards, moved department | 29 of 318 | Old and new department known; the move happened between the first visit in the new department and the last visit in the old one (2 providers in one clean step, 27 with a few weeks or months where both appear). Placed after the last old-department visit | Medium |
| Before 1 Jul 2025 (Sept 2024 to June 2025) | all 318 | Nothing recorded. Assumed to be the first department seen after the upgrade; 57,434 sample visits rely on this | Low |
| Exact day of each move | 29 | Not recoverable | None |

## Alternatives considered

### Alternative A: Type 1 (overwrite the department)

- **Why rejected:** every historical report would silently move past visits to today's department; exactly what compliance flagged.

### Alternative B: use each provider's current department for all history

- **Why rejected:** 3,649 post-upgrade sample visits (4.5%, P18b) were in a department other than the provider's current one; they would all be wrong.

### Alternative C: Type 3 (a "previous department" column)

- **Why rejected:** keeps one change only and loses the dates.

## Consequences

- **What this buys:** past reports by department are right where the data allows, and every inferred figure can be filtered or labelled by confidence.
- **What this costs:** one more dimension with dates; a partial unique index makes two current versions of one provider impossible (test T08, T09 check no overlap and one current version each).
- **What it costs the client if I am wrong:** pre-upgrade department figures (low confidence) could place some visits in the wrong department. They are labelled `inferred`.
- **What would make me revisit this:** an HR or rota record of department moves, which would replace the inference.
- **Limit of tracking from now on:** a move is dated by the refresh that notices it, not the day it happened; with a nightly refresh, the error is at most one day.
- **Seen on the first refresh:** one provider's current department differs from the last department their visits were recorded in, so the first refresh closed their recorded version and opened a new one dated that day (`history_source = detected_by_refresh`). The real move happened somewhere between their last recorded visit and that refresh; for this provider the date is therefore uncertain by up to a few months (the extract ends on 31 Aug 2026), not one day. This is also the first evidence that the forward Type 2 path works.

## What this survives

- Running the refresh twice: no new versions (fingerprint identical).
- A provider moving tomorrow: one version closed, one opened, at the next refresh.