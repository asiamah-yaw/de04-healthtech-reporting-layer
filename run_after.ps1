<#
run_after.ps1 - Phase 4: time the four questions against the REPORTING LAYER,
with exactly the same method as run_before.ps1 (same server, same settings,
1 cold + 5 warm runs, median), at x4 and x12. Then save the plans.
Run from the lab folder:  .\run_after.ps1
#>
$ErrorActionPreference = "Continue"
$queries = @(
    "sql\04_after\q1_specialty_volume.sql",
    "sql\04_after\q2_dx_px_combinations.sql",
    "sql\04_after\q3_readmission_rate.sql",
    "sql\04_after\q4_revenue.sql"
)

foreach ($scale in @("x4", "x12")) {
    $db = "healthtech_$scale"
    foreach ($q in $queries) { .\measure.ps1 -Database $db -Sql $q -Scale $scale -Warm 5 -TimeoutSec 600 }
}

New-Item -ItemType Directory -Force -Path measurements\plans | Out-Null
foreach ($scale in @("x4", "x12")) {
    $db = "healthtech_$scale"
    foreach ($q in $queries) {
        $name = [IO.Path]::GetFileNameWithoutExtension($q)
        $body = (Get-Content $q | Where-Object { $_ -notmatch '^\s*--' }) -join "`n"
        $body = $body.TrimEnd().TrimEnd(';')
        "EXPLAIN (ANALYZE, BUFFERS)`n$body;" | docker compose exec -T db psql -U healthtech -d $db -X |
            Out-File "measurements\plans\after_${name}_$scale.txt" -Encoding utf8
        Write-Host "saved plan: after_${name}_$scale.txt"
    }
}
Write-Host "`nDone. Results appended to measurements\results.csv" -ForegroundColor Green