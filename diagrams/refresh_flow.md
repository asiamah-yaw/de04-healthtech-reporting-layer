# Refresh flow (`sql/03_load/02_refresh.sql`)

Runs every night at 02:00 from the scheduler that already runs on the database server. Takes about 1 minute at today's volume and about 3 minutes at three times it (measured, lab server: 1 min 10 s and 2 min 54 s). Details: `docs/refresh.md`.

```mermaid
flowchart TD
    A["Scheduler starts the refresh at 02:00"] --> B{"Is another refresh already running?<br/>(advisory lock)"}
    B -- yes --> C["Write skipped_already_running to refresh_log and stop"]
    B -- no --> B2["Close any earlier run still marked running<br/>(it crashed): mark it failed"]
    B2 --> D["Write running to refresh_log<br/>(saved on its own)"]
    D --> E["BEGIN one transaction<br/>(REPEATABLE READ: one moment in time)"]
    E --> F["Dimensions: specialties, departments, patients,<br/>diagnosis codes, procedures, dates"]
    F --> G["Provider history (Type 2):<br/>close changed versions, open new ones"]
    G --> H["fact_encounter: rebuild every visit,<br/>work out readmission flags"]
    H --> I["fact_billing: rebuild,<br/>exact duplicate bill lines counted once"]
    I --> J["Bridges: visit to diagnoses, visit to procedures"]
    J --> K["Four summary tables for Q1 to Q4"]
    K --> K2["Record what the clinical system held,<br/>for the health check"]
    K2 --> L["Mark the run succeeded"]
    L --> M["COMMIT: readers switch from<br/>yesterday's numbers to today's at once"]
    M --> N["Refresh statistics, release the lock"]
    N --> Z["refresh_health shows OK"]
    E -. "any error" .-> X["ROLLBACK: yesterday's numbers stay;<br/>the running row is left behind"]
    X --> Y["refresh_health shows FAIL"]
```

Read it top to bottom: only one refresh can run at a time; everything between BEGIN and COMMIT appears to readers at once or not at all; a failure leaves yesterday's complete numbers in place and a visible FAIL in the health check.