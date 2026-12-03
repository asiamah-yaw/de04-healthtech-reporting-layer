<#
measure.ps1 - time one SQL file the way the programme's measurement template asks:
one COLD run, then several WARM runs, median of the warm runs reported.

  Cold run : restart PostgreSQL (empties its memory cache) and clear the Docker
             VM's file cache, so the data must be read from disk again.
  Warm runs: run the same query again straight after, with data already cached.

Every query is run in full. Output is thrown away with \o /dev/null (so nothing is
printed), and the time comes from psql's own \timing. No count(*) wrapper and no
LIMIT, because both change what the database actually does (Learning Path 10.1).

Results are appended to measurements\results.csv.

Usage (from the lab folder, in PowerShell):
  .\measure.ps1 -Database healthtech_x4 -Sql sql\01_before\q1_specialty_volume.sql -Scale x4
  .\measure.ps1 -Database healthtech_x4 -Sql sql\01_before\q3_readmission_rate.sql -Scale x4 -Warm 0 -TimeoutSec 600
#>
param(
    [Parameter(Mandatory)] [string] $Database,          # healthtech_x4 or healthtech_x12
    [Parameter(Mandatory)] [string] $Sql,         # path to the .sql file, relative to the lab folder
    [Parameter(Mandatory)] [string] $Scale,       # label written to the results, e.g. x4
    [int] $Warm = 5,                              # number of warm runs
    [int] $TimeoutSec = 600                       # give up after this many seconds
)

$ErrorActionPreference = "Continue"   # psql writes NOTICEs and timeouts to stderr; we check them ourselves
$sqlInContainer = "/lab/" + ($Sql -replace '\\', '/')
$results = "measurements\results.csv"
New-Item -ItemType Directory -Force -Path measurements | Out-Null
if (-not (Test-Path $results)) {
    "measured_at,scale,database,query,run,milliseconds,status" | Out-File $results -Encoding utf8
}

function Wait-Healthy {
    for ($i = 0; $i -lt 60; $i++) {
        $s = docker inspect -f "{{.State.Health.Status}}" healthtech-db 2>$null
        if ($s -eq "healthy") { return }
        Start-Sleep -Seconds 2
    }
    throw "Database did not become healthy after restart."
}

function Run-Once([string] $label) {
    # Last "Time:" line belongs to the query itself (earlier ones are the SET commands).
    $out = docker compose exec -T db psql -U healthtech -d $Database -X -q `
        -c "SET statement_timeout = '${TimeoutSec}s'" `
        -c "\timing on" -o /dev/null -f $sqlInContainer 2>&1 | Out-String
    $times = [regex]::Matches($out, 'Time:\s+([\d.]+)\s+ms') | ForEach-Object { [double]$_.Groups[1].Value }
    $status = "ok"
    if ($out -match "statement timeout") { $status = "timeout_after_${TimeoutSec}s" }
    elseif ($out -match "ERROR") { $status = "error"; Write-Host $out -ForegroundColor Red }
    $ms = if ($times.Count -gt 0) { $times[-1] } else { "" }
    $name = [IO.Path]::GetFileNameWithoutExtension($Sql)
    "$(Get-Date -Format s),$Scale,$Database,$name,$label,$ms,$status" | Out-File $results -Append -Encoding utf8
    Write-Host ("{0,-6} {1,12} ms  {2}" -f $label, $ms, $status)
    return @{ ms = $ms; status = $status }
}

Write-Host "`n== $Sql on $Database ($Scale)" -ForegroundColor Cyan

# ---- Cold run --------------------------------------------------------------
Write-Host "Restarting PostgreSQL and clearing the file cache for the cold run..."
docker compose restart db | Out-Null
Wait-Healthy
docker run --rm --privileged alpine sh -c "sync; echo 3 > /proc/sys/vm/drop_caches" 2>$null | Out-Null
if ($LASTEXITCODE -ne 0) { Write-Host "(Could not clear the VM file cache; cold run is a PostgreSQL restart only. State this in the report.)" -ForegroundColor Yellow }
$cold = Run-Once "cold"

# ---- Warm runs -------------------------------------------------------------
if ($cold.status -ne "ok" -and $Warm -gt 0) {
    Write-Host "Cold run did not finish; skipping warm runs (they would not finish either)." -ForegroundColor Yellow
    $Warm = 0
}
$warmTimes = @()
for ($i = 1; $i -le $Warm; $i++) {
    $r = Run-Once "warm$i"
    if ($r.status -eq "ok") { $warmTimes += [double]$r.ms }
}

if ($warmTimes.Count -gt 0) {
    $sorted = $warmTimes | Sort-Object
    $n = $sorted.Count
    $median = if ($n % 2) { $sorted[[int][math]::Floor($n / 2)] } else { ($sorted[$n / 2 - 1] + $sorted[$n / 2]) / 2 }
    Write-Host ("MEDIAN of {0} warm runs: {1:N1} ms   |   cold: {2} ms" -f $n, $median, $cold.ms) -ForegroundColor Green
    "$(Get-Date -Format s),$Scale,$Database,$([IO.Path]::GetFileNameWithoutExtension($Sql)),warm_median,$median,ok" | Out-File $results -Append -Encoding utf8
}