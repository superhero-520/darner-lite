# Exercise the real pair runner with temporary files in place of the two GPU runs.
$ErrorActionPreference = 'Stop'
$dir = Join-Path ([IO.Path]::GetTempPath()) ([Guid]::NewGuid().ToString('N'))
$null = New-Item -ItemType Directory -Path $dir
try {
    $pair = Join-Path $dir 'Invoke-DarnerPair.ps1'
    Copy-Item -LiteralPath (Join-Path $PSScriptRoot 'Invoke-DarnerPair.ps1') -Destination $pair
    @'
param($Darner,$Scene,$TestHome,$CacheDir,$Out,$Seconds,$Scenario)
if ((Get-Content -Raw (Join-Path $TestHome 'data/slot')) -notmatch '^original') { throw 'The measured run inherited another run''s autosave.' }
Set-Content -LiteralPath (Join-Path $TestHome 'data/slot') 'changed in test'
if ($Scenario -eq 'warm') {
    if (!(Test-Path -LiteralPath (Join-Path $CacheDir 'primed'))) { throw 'Unprimed cache measured as warm.' }
} else {
    if (Test-Path -LiteralPath $CacheDir) { throw 'Another run reused this cache.' }
    $null = New-Item -ItemType Directory -Path $CacheDir
    Set-Content -LiteralPath (Join-Path $CacheDir 'primed') 'fixture'
}
$null = New-Item -ItemType Directory -Path $Out
Set-Content -LiteralPath (Join-Path $Out 'seconds') $Seconds
if ($Scene -eq 'failure-fixture' -and $TestHome -match 'baseline-') { throw 'simulated allocation failure' }
'@ | Set-Content -LiteralPath (Join-Path $dir 'Measure-Darner.ps1')
    @'
param($Baseline,$Candidate)
if (!(Test-Path -LiteralPath (Join-Path $Baseline 'seconds')) -or !(Test-Path -LiteralPath (Join-Path $Candidate 'seconds'))) { throw 'Missing paired artifacts.' }
[pscustomobject]@{ metric='duration'; baseline=(Get-Content (Join-Path $Baseline 'seconds')); candidate=(Get-Content (Join-Path $Candidate 'seconds')); change_pct=0; status='observed' }
'@ | Set-Content -LiteralPath (Join-Path $dir 'Compare-Darner.ps1')
    $seed = New-Item -ItemType Directory -Path (Join-Path $dir 'seed')
    Set-Content -LiteralPath (Join-Path $seed.FullName 'slot') 'original'
    $out = Join-Path $dir 'results'
    $common = @{ Baseline=$pair; Candidate=$pair; GameExe=$pair; Scene='fixture'; Console='series-s'; Dlss='off'; SeedData=$seed.FullName; Scenario=@('cold','warm','transition','soak'); Seconds=10; SoakSeconds=60 }
    & $pair @common -Out $out -Pairs 2
    $table = @(Import-Csv -LiteralPath (Join-Path $out 'comparison.csv'))
    if ($table.Count -ne 8 -or @($table | Where-Object { $_.scenario -eq 'soak' -and $_.baseline -eq 60 }).Count -ne 2 -or
        (Get-Content -LiteralPath (Join-Path $seed.FullName 'slot')) -ne 'original') { throw 'Paired scenarios or seed isolation failed.' }
    $runRows = @(Import-Csv -LiteralPath (Join-Path $out 'runs.csv'))
    if ($runRows[0].side -ne 'baseline' -or $runRows[2].side -ne 'candidate' -or $runRows.Count -ne 20) { throw 'Unexpected AB/BA order or missing warm primes.' }
    $fail = Join-Path $dir 'failed-result'
    $common.Scene='failure-fixture'; $common.Scenario='cold'
    & $pair @common -Out $fail
    $failedPair = Import-Csv -LiteralPath (Join-Path $fail 'comparison.csv')
    if ($failedPair.status -ne 'incomplete_pair' -or $failedPair.baseline -ne 'False' -or $failedPair.candidate -ne 'True') { throw 'Failed baseline was counted as a valid pair.' }
    try { & $pair @common -Out (Join-Path $seed.FullName 'inside'); throw 'Nested seed output accepted.' } catch { if ($_.Exception.Message -notlike '*outside the seed*') { throw } }
    Write-Host 'PASS: cold, warm with private priming, transition and soak pairs; source save unchanged, nested output rejected.'
} finally { Remove-Item -LiteralPath $dir -Recurse -Force }
