<#
run_crash_test.ps1 - prove that a refresh which fails half way changes nothing, and
that simply running the refresh again puts everything right.

On the SAMPLE database (healthtech), so it takes seconds, not minutes:
  1. fingerprint of the reporting layer, and of every clinical table
  2. a refresh made to fail half way (every statement limited to 1.5 seconds)
  3. the refresh log and health check: the failed run shows as FAIL
  4. fingerprint again: must be identical to step 1 (nothing half-loaded)
  5. a normal refresh
  6. the refresh log and health check: the failed run is closed as "failed", all OK
  7. both fingerprints again: must be identical to step 1 (the clinical data never changed)

For the lab sample only: never run it against a production database (step 2 makes a
refresh fail on purpose). The fingerprints it prints are hashes, not data.

Output: measurements\tests_crash_then_rerun_sample.txt
Run from the lab folder:  .\run_crash_test.ps1
#>
$ErrorActionPreference = "Continue"   # step 2 is meant to fail; psql writes its error to stderr
$db  = "healthtech"
$out = "measurements\tests_crash_then_rerun_sample.txt"
$log    = "SELECT run_id, status, notes FROM reporting.refresh_log ORDER BY run_id DESC LIMIT 3"
$health = "SELECT check_no, check_name, status FROM reporting.refresh_health ORDER BY check_no"

"Crash-then-rerun test on the sample database, $(Get-Date -Format s)" | Out-File $out -Encoding utf8

function Step([string] $title, [string[]] $psqlArgs, [string] $pgOptions = "") {
    "`n== $title" | Out-File $out -Append -Encoding utf8
    $envArgs = @()
    if ($pgOptions) { $envArgs = @("-e", "PGOPTIONS=$pgOptions") }
    docker compose exec -T @envArgs db psql -U healthtech -d $db -X @psqlArgs 2>&1 |
        ForEach-Object { "$_" } | Out-File $out -Append -Encoding utf8
}

Step "0. Make sure the health check view exists on this database" @("-q", "-f", "/lab/sql/06_improvement/01_refresh_health.sql")
Step "1. Fingerprint before" @("-f", "/lab/sql/tests/02_fingerprint.sql")
Step "1b. Clinical data fingerprint before" @("-f", "/lab/sql/tests/04_clinical_fingerprint.sql")
Step "2. Refresh made to fail half way (statement_timeout = 1.5 s)" @("-q", "-f", "/lab/sql/03_load/02_refresh.sql") "-c statement_timeout=1500"
Step "3. Log and health check after the failure" @("-c", $log, "-c", $health)
Step "4. Fingerprint after the failure (must equal step 1)" @("-f", "/lab/sql/tests/02_fingerprint.sql")
Step "5. Normal re-run" @("-q", "-f", "/lab/sql/03_load/02_refresh.sql")
Step "6. Log and health check after the re-run" @("-c", $log, "-c", $health)
Step "7. Fingerprint after the re-run (must equal step 1)" @("-f", "/lab/sql/tests/02_fingerprint.sql")
Step "7b. Clinical data fingerprint after two refreshes (must equal step 1b)" @("-f", "/lab/sql/tests/04_clinical_fingerprint.sql")

Get-Content $out
