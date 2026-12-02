<#
run_before.ps1 - Phase 1: time the four questions against the clinical schema
as it is, at the default scale (x4) and at three times it (x12).

Q3 (readmission) is run once per scale with a 10-minute cap: it re-reads every
encounter for every discharge, so it is not expected to finish, and five warm
runs of something that cannot finish would only cost an hour each.

Then it saves the query plans to measurements\plans\ as evidence of WHY each is slow.
Run from the lab folder:  .\run_before.ps1
#>
$ErrorActionPreference = "Continue"   # psql writes NOTICEs and timeouts to stderr; we check them ourselves
$queries = @(
    "sql\01_before\q1_specialty_volume.sql",
    "sql\01_before\q2_dx_px_combinations.sql",
    "sql\01_before\q4_revenue.sql"
)

foreach ($scale in @("x4", "x12")) {
    $db = "healthtech_$scale"
    foreach ($q in $queries) { .\measure.ps1 -Database $db -Sql $q -Scale $scale -Warm 5 -TimeoutSec 600 }
    .\measure.ps1 -Database $db -Sql "sql\01_before\q3_readmission_rate.sql" -Scale $scale -Warm 0 -TimeoutSec 600
}

# ---- Plans: EXPLAIN (ANALYZE, BUFFERS) shows what actually happened.
# Q3 gets plain EXPLAIN (the plan only), because ANALYZE would have to finish running it.
New-Item -ItemType Directory -Force -Path measurements\plans | Out-Null
foreach ($scale in @("x4", "x12")) {
    $db = "healthtech_$scale"
    foreach ($q in $queries + "sql\01_before\q3_readmission_rate.sql") {
        $name = [IO.Path]::GetFileNameWithoutExtension($q)
        $body = (Get-Content $q | Where-Object { $_ -notmatch '^\s*--' }) -join "`n"
        $prefix = if ($name -like "q3*") { "EXPLAIN" } else { "EXPLAIN (ANALYZE, BUFFERS)" }
        $body = $body.TrimEnd().TrimEnd(';')
        "$prefix`n$body;" | docker compose exec -T db psql -U healthtech -d $db -X |
            Out-File "measurements\plans\before_${name}_$scale.txt" -Encoding utf8
        Write-Host "saved plan: before_${name}_$scale.txt"
    }
}
Write-Host "`nDone. Results: measurements\results.csv   Plans: measurements\plans\" -ForegroundColor Green