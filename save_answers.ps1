<#
save_answers.ps1 - save the ANSWERS to the four questions (not just their timings).
  * after-queries (reporting layer) on the sample, x4 and x12
  * before-queries (clinical schema as-is) on the sample, so the two can be compared
    (Q3 before is skipped: it does not finish even on the sample)
Readmission RATES should be read from the sample: the enlarged copies keep the same
patients, so each patient has more visits and the rate rises (measurement report, caveats).
Output: measurements\answers\<before|after>_<query>_<scale>.txt
#>
$ErrorActionPreference = "Continue"
New-Item -ItemType Directory -Force -Path measurements\answers | Out-Null
$dbs = @{ "sample" = "healthtech"; "x4" = "healthtech_x4"; "x12" = "healthtech_x12" }

foreach ($scale in @("sample", "x4", "x12")) {
    foreach ($q in Get-ChildItem sql\04_after\q*.sql) {
        $out = "measurements\answers\after_$($q.BaseName)_$scale.txt"
        docker compose exec -T db psql -U healthtech -d $dbs[$scale] -X -f "/lab/sql/04_after/$($q.Name)" |
            Out-File $out -Encoding utf8
        Write-Host "saved $out"
    }
}
foreach ($name in @("q1_specialty_volume", "q2_dx_px_combinations", "q4_revenue")) {
    $out = "measurements\answers\before_${name}_sample.txt"
    docker compose exec -T db psql -U healthtech -d healthtech -X -f "/lab/sql/01_before/$name.sql" |
        Out-File $out -Encoding utf8
    Write-Host "saved $out"
}