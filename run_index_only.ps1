<#
run_index_only.ps1 - LO5: would indexes alone have been enough?
Times the SAME four before-queries against an indexed COPY of the clinical tables
(schema index_only, built by sql\05_index_only\00_setup_index_only_copy.sql),
with the same method as run_before.ps1 and run_after.ps1, at x4 and x12.
#>
$ErrorActionPreference = "Continue"
$queries = Get-ChildItem sql\05_index_only\q*.sql | ForEach-Object { "sql\05_index_only\" + $_.Name }
foreach ($scale in @("x4", "x12")) {
    foreach ($q in $queries) {
        .\measure.ps1 -Database "healthtech_$scale" -Sql $q -Scale "$scale-index-only" -Warm 5 -TimeoutSec 600
    }
}
Write-Host "`nDone. Results appended to measurements\results.csv (scale = x4-index-only / x12-index-only)" -ForegroundColor Green