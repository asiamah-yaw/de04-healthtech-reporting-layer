<#
run_review_checks.ps1 - the runs added after an independent review (3 Dec 2026).
Takes about 15 minutes. Run from the lab folder:  .\run_review_checks.ps1

  1. Upgrade every database's refresh log (adds the clinical snapshot columns; drops nothing),
     refresh it once (records the snapshot) and re-install the health check, which now reads
     the snapshot instead of the clinical tables.
  2. Save the health check and the failure demo at x4 and x12 (replaces the old evidence).
  3. Time the well-written before-query for readmission (q3b, window function) at x4 and x12,
     save its plans, and save its answer on the sample.
  4. Time ADR-003's alternative: the four questions straight from the fact tables (no summaries).
  5. Check the production roles script (rolled back; leaves nothing behind).
  6. Run the crash test again (now also proves the clinical data never changes).
#>
$ErrorActionPreference = "Continue"
function Psql([string] $db, [string[]] $psqlArgs) {
    docker compose exec -T db psql -U healthtech -d $db -X @psqlArgs 2>&1 | ForEach-Object { "$_" }
}

# ---- 1. upgrade, refresh, health view --------------------------------------------
foreach ($db in @("healthtech", "healthtech_x4", "healthtech_x12")) {
    Write-Host "`n== $db : upgrade, refresh, health check" -ForegroundColor Cyan
    Psql $db @("-v", "ON_ERROR_STOP=1", "-q", "-f", "/lab/sql/02_layer/02_add_refresh_snapshot_columns.sql")
    Psql $db @("-v", "ON_ERROR_STOP=1", "-q", "-f", "/lab/sql/03_load/02_refresh.sql")
    Psql $db @("-v", "ON_ERROR_STOP=1", "-q", "-f", "/lab/sql/06_improvement/01_refresh_health.sql")
}

# ---- 2. evidence for the improvement ----------------------------------------------
foreach ($s in @("x4", "x12")) {
    Psql "healthtech_$s" @("-c", "SELECT * FROM reporting.refresh_health ORDER BY check_no") |
        Out-File "measurements\improvement_health_$s.txt" -Encoding utf8
}
Psql "healthtech_x4" @("-f", "/lab/sql/06_improvement/02_demo_failed_refresh.sql") |
    Out-File "measurements\improvement_demo_failure_x4.txt" -Encoding utf8

# ---- 3. readmission before-query, written well --------------------------------------
$q3b = "sql\01_before\q3b_readmission_rate_window.sql"
foreach ($s in @("x4", "x12")) { .\measure.ps1 -Database "healthtech_$s" -Sql $q3b -Scale $s -Warm 5 -TimeoutSec 600 }
$body = ((Get-Content $q3b | Where-Object { $_ -notmatch '^\s*--' }) -join "`n").TrimEnd().TrimEnd(';')
foreach ($s in @("x4", "x12")) {
    "EXPLAIN (ANALYZE, BUFFERS)`n$body;" | docker compose exec -T db psql -U healthtech -d "healthtech_$s" -X |
        Out-File "measurements\plans\before_q3b_readmission_rate_window_$s.txt" -Encoding utf8
}
Psql "healthtech" @("-f", "/lab/sql/01_before/q3b_readmission_rate_window.sql") |
    Out-File "measurements\answers\before_q3b_readmission_rate_window_sample.txt" -Encoding utf8

# ---- 4. ADR-003 alternative A: straight from the fact tables ------------------------
foreach ($s in @("x4", "x12")) {
    foreach ($q in Get-ChildItem sql\08_facts_direct\q*.sql) {
        .\measure.ps1 -Database "healthtech_$s" -Sql "sql\08_facts_direct\$($q.Name)" -Scale "$s-facts-direct" -Warm 5 -TimeoutSec 600
    }
}

# ---- 5. production roles (rolled back) ----------------------------------------------
Psql "healthtech" @("-f", "/lab/sql/tests/05_production_roles_check.sql") |
    Out-File "measurements\tests_production_roles_sample.txt" -Encoding utf8

# ---- 6. crash test again ------------------------------------------------------------
.\run_crash_test.ps1 | Out-Null

Write-Host "`nDone. New or updated evidence:" -ForegroundColor Green
Get-ChildItem measurements\improvement_*.txt, measurements\tests_production_roles_sample.txt,
              measurements\tests_crash_then_rerun_sample.txt, measurements\answers\before_q3b*,
              measurements\plans\before_q3b* | Select-Object Name, LastWriteTime
Write-Host "`nNew timings (warm medians):" -ForegroundColor Green
Import-Csv measurements\results.csv | Where-Object { $_.run -eq "warm_median" -and ($_.query -like "q3b*" -or $_.scale -like "*facts-direct") } |
    Select-Object scale, query, milliseconds | Format-Table -AutoSize
