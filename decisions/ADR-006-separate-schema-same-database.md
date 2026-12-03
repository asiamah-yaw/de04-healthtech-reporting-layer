# ADR-006: The reporting layer is a separate schema beside the clinical one, read-only towards it

- **Status:** Accepted
- **Date:** 2026-12-03
- **Decision owner:** Yaw Asiamah

## Context

The brief allows "a separate schema or database on existing infrastructure" and requires that the clinical database is never touched and no new products are bought. The load has to read the clinical tables.

## Decision

All reporting tables live in the schema `reporting` in the same database as `clinical`. The load only reads `clinical` (every statement on it is a SELECT). Nothing is created in `clinical`: tests T11 and T12 confirm it still has only its 8 primary-key indexes, 8 tables, no foreign keys and no triggers. The readmission search uses an index on a temporary copy of the visits that disappears after each refresh.

## Alternatives considered

### Alternative A: a separate database

- **How it would work:** the reporting tables in their own database, reading the clinical one through a cross-database link.
- **Why it is attractive:** stronger separation; could later sit on another server.
- **Why rejected:** on one server it gives no extra protection for bedside systems (same CPU and memory), and the cross-database link is an extra moving part someone must understand. The schema boundary plus read-only access gives the same promise with plain SQL.

### Alternative B: views on the clinical tables

- **Why rejected:** every report would still run against the clinical tables at query time; that is the problem being solved.

## Consequences

- **What this buys:** simple, readable load SQL; the clinical schema is checked unchanged on every test run (T11, T12: same 8 tables and indexes, no keys or triggers added), and the load only ever reads it.
- **What this costs:** the refresh shares the server with bedside systems while it runs (57 s at x4, 2 min 15 s at x12), so it is scheduled at 02:00 when clinical load is lowest.
- **What it costs the client if I am wrong:** if the nightly refresh ever slowed the clinical system, the DBA would have to move it, or move the layer to a replica.
- **What would make me revisit this:** the refresh window growing, or the DBA providing a read replica, which the same SQL could read from.
- **Production note (not testable in the lab):** the load should run as a database role with read-only rights on `clinical` and write rights only on `reporting`; in the lab sandbox one user owns both.

## What this survives

- 3x data: refresh 2 min 15 s.
- Dropping the whole layer: `DROP SCHEMA reporting CASCADE` leaves the clinical system exactly as it was.