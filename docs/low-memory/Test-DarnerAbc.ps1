# Hardware-free exercise of the real schedule, statistics, acceptance checks and reports.
$ErrorActionPreference='Stop'
$root=Join-Path ([IO.Path]::GetTempPath()) ([guid]::NewGuid().ToString('N'))
$tools=New-Item -ItemType Directory -Path (Join-Path $root 'tools')
try {
    foreach ($file in 'Invoke-DarnerAbc.ps1','Compare-Darner.ps1','Write-DarnerAbcReport.ps1','Read-DarnerMemoryLog.ps1') { Copy-Item (Join-Path $PSScriptRoot $file) $tools.FullName }
    @'
param($Source,$Out,$ReviewSource)
$sides=@{}
foreach($s in 'A','B','C'){
    $null=New-Item -ItemType Directory -Path $Out -Force
    $exe=Join-Path $Out "$s.exe"
    $s | Set-Content -LiteralPath $exe -Encoding ascii
    $sides[$s]=[pscustomobject]@{revision=$s;head=$s;gpuTree=$s;sha256=(Get-FileHash -LiteralPath $exe).Hash;exe=$exe}
}
[pscustomobject]@{sides=$sides;preflight=@{cim='fixture'}}
'@ | Set-Content -LiteralPath (Join-Path $tools.FullName 'Build-DarnerAbc.ps1')
    @'
param($Scene,$Console,$Dlss,$Warmup,$GameExe,$Darner,$TestHome,$CacheDir,$Out,$Scenario,$Seconds)
if((Get-Content -LiteralPath (Join-Path $TestHome 'data/slot')) -ne 'seed'){throw 'Dirty starting save.'}
'changed'|Set-Content -LiteralPath (Join-Path $TestHome 'data/slot')
if ($Scenario -eq 'warm') {
    if (!(Test-Path -LiteralPath (Join-Path $CacheDir 'primed'))) {throw 'Missing warm prime.'}
} else {
    if(Test-Path -LiteralPath $CacheDir){throw 'Cache was reused.'}
    $null=New-Item -ItemType Directory -Path $CacheDir
    if($Scenario -eq 'prime'){'ok'|Set-Content -LiteralPath (Join-Path $CacheDir 'primed')}
}
$null=New-Item -ItemType Directory -Path $Out
$fail=$Out -match 'cold-01-B[\\/]attempt-0001'
$end=1000000L+$Seconds*1000000L
@{scene=$Scene;console=$Console;seconds=$Seconds;start_us=1000000L;end_us=$end;completed=(!$fail);exit_code=$(if($fail){9}else{0});
    build_sha256=(Get-FileHash -LiteralPath $Darner).Hash;adapter='fixture';scenario=$Scenario;output_pixels='1920x1080';log_signals=@{oom_hresult_lines=0}} |
    ConvertTo-Json|Set-Content -LiteralPath (Join-Path $Out 'run.json')
if($fail){throw 'fixture allocation failure'}
'unix_us,host_row,rows_lost,present_status,frame_ms,vram_age_ms','900000,1,0,0,100,','1000000,2,0,0,100,','1100000,3,0,0,100,',"$end,4,0,0,100," | Set-Content -LiteralPath (Join-Path $Out 'frames.csv')
'elapsed_ms,working_set_bytes,private_bytes,system_commit_bytes,system_commit_limit_bytes','0,222,333,500,1000' | Set-Content -LiteralPath (Join-Path $Out 'memory.csv')
& "$PSScriptRoot/Compare-Darner.ps1" -Baseline $Out
'@ | Set-Content -LiteralPath (Join-Path $tools.FullName 'Measure-Darner.ps1')
    $seed=New-Item -ItemType Directory -Path (Join-Path $root 'seed')
    'seed' | Set-Content -LiteralPath (Join-Path $seed.FullName 'slot')
    $game=Join-Path $root 'game.fixture'; 'test'|Set-Content -LiteralPath $game
    $out=Join-Path $root 'results'
    $abc=Join-Path $tools.FullName 'Invoke-DarnerAbc.ps1'
    $opts=@{Source=$root;Out=$out;SeedData=$seed.FullName;GameExe=$game;Scene='synthetic';Console='series-x';Dlss='quality';Seconds=10;SoakSeconds=60;Warmup=5;Scenario=@('cold','warm','transition','soak')}
    try { & $abc @opts -MaxNewRuns 2; throw 'Failed slot was silently accepted.' } catch { if($_.Exception.Message -notlike '1 scheduled samples failed*'){throw} }
    $summary=(Get-Content -Raw -LiteralPath (Join-Path $out 'report.json')|ConvertFrom-Json).summary
    if ($summary.ok -ne 1 -or $summary.failed -ne 1 -or $summary.pending -ne 10 -or $summary.planned -ne 12) { throw 'Partial checkpoint lost planned samples.' }
    # Model a stopped process after its private attempt directory was allocated.
    $null=New-Item -ItemType Directory -Path (Join-Path $out 'runs/cold-01-C/attempt-0001') -Force
    try { & $abc @opts -Resume; throw 'First failure excluded from resumed report.' } catch { if($_.Exception.Message -notlike '1 scheduled samples failed*'){throw} }
    $before=Get-Content -Raw -LiteralPath (Join-Path $out 'report.json')|ConvertFrom-Json
    if ($before.summary.ok -ne 11 -or $before.summary.failed -ne 1 -or $before.summary.interruptedAttempts -ne 1 -or $before.summary.attempts -ne 13) { throw 'Resume repeated successes or discarded failed/interrupted attempts.' }
    $missing=@($before.comparisons|Where-Object status -eq 'missing_run')
    if ($missing.Count -ne 2) { throw 'Missing pairs did not stay in the report.' }
    & $abc @opts -Resume -RetryFailed
    $report=Get-Content -Raw -LiteralPath (Join-Path $out 'report.json')|ConvertFrom-Json
    if ($report.summary.ok -ne 12 -or $report.summary.attempts -ne 14 -or $report.summary.failedAttempts -ne 1 -or $report.summary.firstAttemptOk -ne 10) { throw 'Retry hid the initial failure.' }
    if (($report.scheduled.side -join '') -ne 'ABCBCACABCBA' -or $report.summary.rejectedComparisons -ne 0) { throw 'Rotation or compatibility checks failed.' }
    $csv=@(Import-Csv -LiteralPath (Join-Path $out 'comparison.csv'))
    if (@($csv | Where-Object metric -eq 'rendered_fps').Count -ne 12 -or !(Test-Path (Join-Path $out 'report.html')) -or (Get-Content (Join-Path $seed.FullName 'slot')) -ne 'seed') { throw 'Summary files or starting save incorrect.' }
    $opts.Scene='changed'
    try { & $abc @opts -Resume; throw 'Changed scenario accepted.' } catch { if($_.Exception.Message -notlike 'Campaign identity changed*'){throw} }
    $opts.Scene='synthetic'
    Add-Content -LiteralPath (Join-Path $out 'runs/cold-01-A/attempt-0001/measured/frames.csv') -Value 'tampered'
    try { & $abc @opts -Resume; throw 'Changed stored capture accepted.' } catch { if($_.Exception.Message -notlike 'Completed sample changed*'){throw} }
    Write-Host 'PASS: 12 scheduled samples, four scenarios, rotating order, save/cache isolation, interruption, failed attempt, retry, and digest checks.'
} finally { Remove-Item -LiteralPath $root -Recurse -Force }
