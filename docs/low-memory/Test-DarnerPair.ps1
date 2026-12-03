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
Set-Content -LiteralPath (Join-Path $Out 'scene') $Scene
if ($Scene -eq 'failure-fixture' -and $TestHome -match 'baseline-') { throw 'simulated <allocation> failure' }
'@ | Set-Content -LiteralPath (Join-Path $dir 'Measure-Darner.ps1')
    @'
param($Baseline,$Candidate)
if (!(Test-Path -LiteralPath (Join-Path $Baseline 'seconds')) -or !(Test-Path -LiteralPath (Join-Path $Candidate 'seconds'))) { throw 'Missing paired artifacts.' }
if ((Get-Content (Join-Path $Baseline 'scene')) -eq 'mismatch-fixture') { throw 'Run parameters differ: adapter' }
[pscustomobject]@{ metric='rendered_fps'; baseline=30; candidate=33; change_pct=10; status='observed' }
[pscustomobject]@{ metric='low1_fps'; baseline=25; candidate=25; change_pct=0; status='observed' }
[pscustomobject]@{ metric='slowest1_fps'; baseline=15; candidate=18; change_pct=20; status='observed' }
[pscustomobject]@{ metric='n_slowest1'; baseline=4; candidate=5; change_pct=25; status='observed' }
[pscustomobject]@{ metric='slowest01_fps'; baseline=$null; candidate=$null; change_pct=$null; status='missing_both' }
[pscustomobject]@{ metric='peak_system_commit_bytes'; baseline=1GB; candidate=2GB; change_pct=100; status='observed' }
[pscustomobject]@{ metric='sum_copyback_mb'; baseline=0; candidate=2; change_pct=$null; status='observed' }
[pscustomobject]@{ metric='sum_waited_card_ms'; baseline=30; candidate=$null; change_pct=$null; status='missing_candidate' }
[pscustomobject]@{ metric='duration'; baseline=(Get-Content (Join-Path $Baseline 'seconds')); candidate=(Get-Content (Join-Path $Candidate 'seconds')); change_pct=0; status='observed' }
'@ | Set-Content -LiteralPath (Join-Path $dir 'Compare-Darner.ps1')
    $seed = New-Item -ItemType Directory -Path (Join-Path $dir 'seed')
    Set-Content -LiteralPath (Join-Path $seed.FullName 'slot') 'original'
    $out = Join-Path $dir 'results'
    $common = @{ Baseline=$pair; Candidate=$pair; GameExe=$pair; Scene='fixture <A&B>'; Console='series-s'; Dlss='off'; SeedData=$seed.FullName; Scenario=@('cold','warm','transition','soak'); Seconds=10; SoakSeconds=60 }
    & $pair @common -Out $out -Pairs 2
    $table = @(Import-Csv -LiteralPath (Join-Path $out 'comparison.csv'))
    if (@($table | Where-Object metric -eq duration).Count -ne 8 -or @($table | Where-Object { $_.scenario -eq 'soak' -and $_.metric -eq 'duration' -and $_.baseline -eq 60 }).Count -ne 2 -or
        (Get-Content -LiteralPath (Join-Path $seed.FullName 'slot')) -ne 'original') { throw 'Paired scenarios or seed isolation failed.' }
    $runRows = @(Import-Csv -LiteralPath (Join-Path $out 'runs.csv'))
    if ($runRows[0].side -ne 'baseline' -or $runRows[2].side -ne 'candidate' -or $runRows.Count -ne 20) { throw 'Unexpected AB/BA order or missing warm primes.' }
    $html = Get-Content -Raw -LiteralPath (Join-Path $out 'comparison.html')
    foreach ($scenario in $common.Scenario) {
        foreach ($repeat in 1,2) {
            if ([regex]::Matches($html, "<h2>$scenario / pair ${repeat}</h2>").Count -ne 1) { throw 'A repeated scenario was omitted or merged.' }
        }
    }
    foreach ($text in 'fixture &lt;A&amp;B&gt;', '1000 / P99.9', 'Raw rendered FPS</th><td>30</td><td>33</td><td>10%',
        '1% low from P99 (FPS)</th><td>25</td><td>25</td><td>0%', 'Slowest 1% by mean frame time (FPS)</th><td>15</td><td>18</td><td>20%',
        'Intervals in slowest 1%</th><td>4</td><td>5</td>', 'Slowest 0.1% by mean frame time (FPS)</th><td>n/a</td><td>n/a</td><td>n/a</td><td>missing both',
        'Peak system commit (MiB)</th><td>1024</td><td>2048</td><td>100%', 'Copyback (MB)</th><td>0</td><td>2</td><td>n/a', 'Fence wait (ms)</th><td>30</td><td>n/a</td><td>n/a</td><td>missing candidate') {
        if (!$html.Contains($text)) { throw "Missing report evidence: $text" }
    }
    $fail = Join-Path $dir 'failed-result'
    $common.Scene='failure-fixture'; $common.Scenario='cold'
    & $pair @common -Out $fail
    $failedPair = Import-Csv -LiteralPath (Join-Path $fail 'comparison.csv')
    if ($failedPair.status -ne 'incomplete_pair' -or $failedPair.baseline -ne 'False' -or $failedPair.candidate -ne 'True') { throw 'Failed baseline was counted as a valid pair.' }
    $invalid = Get-Content -Raw -LiteralPath (Join-Path $fail 'comparison.html')
    if (!$invalid.Contains('incomplete_pair') -or !$invalid.Contains('baseline/cold') -or !$invalid.Contains('simulated &lt;allocation&gt; failure') -or $invalid.Contains('Raw rendered FPS</th>')) { throw 'Incomplete run was presented as a comparison.' }
    $mismatch = Join-Path $dir 'mismatch'
    $common.Scene = 'mismatch-fixture'
    & $pair @common -Out $mismatch
    $invalid = Get-Content -Raw -LiteralPath (Join-Path $mismatch 'comparison.html')
    if (!$invalid.Contains('Run parameters differ: adapter') -or $invalid.Contains('Raw rendered FPS</th>')) { throw 'Comparison refusal omitted.' }
    try { & $pair @common -Out (Join-Path $seed.FullName 'inside'); throw 'Nested seed output accepted.' } catch { if ($_.Exception.Message -notlike '*outside the seed*') { throw } }
    Write-Host 'PASS: cold, warm with private priming, transition and soak pairs; source save unchanged, report includes separate pairs, missing data and failed runs.'
} finally { Remove-Item -LiteralPath $dir -Recurse -Force }
