[CmdletBinding()]
param([Parameter(Mandatory)][string]$Out)
$ErrorActionPreference='Stop'
$root=(Get-Item -LiteralPath $Out).FullName
$plan=Get-Content -Raw -LiteralPath (Join-Path $root 'plan.json') | ConvertFrom-Json
$rows=New-Object 'Collections.Generic.List[object]'
$attempts=New-Object 'Collections.Generic.List[object]'
$metrics=New-Object 'Collections.Generic.List[object]'
$comparisons=New-Object 'Collections.Generic.List[object]'
$paths=@{}
foreach ($job in $plan.jobs) {
    $dir=Join-Path $root "runs/$($job.id)"
    $status='pending'; $count=0; $latest=$null
    if (Test-Path -LiteralPath $dir) {
        foreach ($attempt in @(Get-ChildItem -LiteralPath $dir -Directory -Filter 'attempt-*' | Sort-Object Name)) {
            $count++
            $receipt=Join-Path $attempt.FullName 'outcome.json'
            $outcome=if (Test-Path -LiteralPath $receipt) { Get-Content -Raw -LiteralPath $receipt | ConvertFrom-Json } else { [pscustomobject]@{ status='interrupted'; stage=$null } }
            $status=$outcome.status
            $runDir=Join-Path $attempt.FullName 'measured'
            $runMeta=Join-Path $runDir 'run.json'
            if ($outcome.stage -eq 'prime') { $runMeta=Join-Path $attempt.FullName 'prime/run.json' }
            $meta=if(Test-Path -LiteralPath $runMeta){ Get-Content -Raw -LiteralPath $runMeta | ConvertFrom-Json }
            $attempts.Add([pscustomobject]@{ id=$job.id; side=$job.side; scenario=$job.scenario; round=$job.round; attempt=$count; status=$status; stage=$outcome.stage;
                exit_code=$meta.exit_code; oom_hresult_lines=$meta.log_signals.oom_hresult_lines })
            if ($status -eq 'ok') { $latest=$runDir }
        }
    }
    $rows.Add([pscustomobject]@{ id=$job.id; side=$job.side; scenario=$job.scenario; round=$job.round; status=$status; attempts=$count })
    if ($latest) {
        $paths[$job.id]=$latest
        $m=Get-Content -Raw -LiteralPath (Join-Path $latest 'metrics.json') | ConvertFrom-Json
        foreach ($p in $m.PSObject.Properties) { $metrics.Add([pscustomobject]@{ id=$job.id; side=$job.side; scenario=$job.scenario; round=$job.round; metric=$p.Name; value=$p.Value }) }
    }
}
# Each comparison goes through the existing capture-completeness, hardware and settings checks.
foreach ($j in @($plan.jobs | Where-Object side -eq 'A')) {
    foreach ($pair in 'AB','BC','AC') {
        $left=('{0}-{1:D2}-{2}' -f $j.scenario,$j.round,$pair[0])
        $right=('{0}-{1:D2}-{2}' -f $j.scenario,$j.round,$pair[1])
        $values=@()
        if ($paths[$left] -and $paths[$right]) {
            try { $values=@(& "$PSScriptRoot/Compare-Darner.ps1" -Baseline $paths[$left] -Candidate $paths[$right]) }
            catch { $values=@([pscustomobject]@{ metric='run_valid';status='incompatible_or_invalid_window' }); Write-Warning "$left / $right comparison refused: $($_.Exception.Message)" }
        } else { $values=@([pscustomobject]@{ metric='run_valid';status='missing_run' }) }
        foreach ($v in $values) { $comparisons.Add([pscustomobject]@{scenario=$j.scenario;round=$j.round;pair=$pair;metric=$v.metric;baseline=$v.baseline;candidate=$v.candidate;change_pct=$v.change_pct;status=$v.status}) }
    }
}
function Export-Rows($items,$file,$header) {
    if ($items.Count) { $items | Export-Csv -NoTypeInformation -Encoding UTF8 -LiteralPath (Join-Path $root $file) }
    else { $header | Set-Content -Encoding UTF8 -LiteralPath (Join-Path $root $file) }
}
Export-Rows $rows 'runs.csv' 'id,side,scenario,round,status,attempts'
Export-Rows $attempts 'attempts.csv' 'id,side,scenario,round,attempt,status,stage,exit_code,oom_hresult_lines'
Export-Rows $metrics 'metrics.csv' 'id,side,scenario,round,metric,value'
Export-Rows $comparisons 'comparison.csv' 'scenario,round,pair,metric,baseline,candidate,change_pct,status'
$ok=@($rows|Where-Object status -eq 'ok').Count
$failed=@($rows|Where-Object status -eq 'failed').Count
$invalid=@($comparisons|Where-Object status -eq 'incompatible_or_invalid_window').Count
$summary=[ordered]@{ planned=$rows.Count; ok=$ok; failed=$failed; pending=($rows.Count-$failed-$ok); attempts=$attempts.Count;
    failedAttempts=@($attempts|Where-Object status -eq 'failed').Count; interruptedAttempts=@($attempts|Where-Object status -eq 'interrupted').Count;
    rejectedComparisons=$invalid; firstAttemptOk=@($attempts|Where-Object { $_.attempt -eq 1 -and $_.status -eq 'ok' }).Count }
[ordered]@{ fingerprint=$plan.fingerprint; sides=$plan.config.sides; summary=$summary; scheduled=$rows; attempts=$attempts; metrics=$metrics; comparisons=$comparisons } |
    ConvertTo-Json -Depth 8 | Set-Content -Encoding UTF8 -LiteralPath (Join-Path $root 'report.json')
$focus='rendered_fps','low1_fps','low01_fps','slowest1_fps','slowest01_fps','p50_ms','p95_ms','p99_ms','p99.9_ms','peak_vram_used_mb','peak_shared_used_mb','peak_working_set_bytes','peak_private_bytes','sum_waited_card_ms','sum_copies_mb','sum_copyback_mb','sum_pipe_wait_ms','peak_process_engine_pct','n_gpu_engine_samples','mean_process_cpu_cores','oom_hresult_lines','run_valid'
$html=@('<!doctype html><html lang="en"><meta charset="utf-8"><title>Darner A/B/C</title><style>body{font:1rem system-ui;margin:2rem}table{border-collapse:collapse;margin-bottom:2rem}td,th{padding:.25rem .55rem;border:1px solid #aaa}th{text-align:left}</style><h1>Darner A/B/C</h1>',
    "<p>Complete $ok / $($rows.Count). Failed slots $failed. Pending $($summary.pending). First-attempt successes $($summary.firstAttemptOk) / $($rows.Count). Failed attempts $($summary.failedAttempts). Interrupted attempts $($summary.interruptedAttempts).</p>",
    '<p>FPS counts rendered host Presents with frame generation disabled. A/B is the frozen first-round pair. B/C includes a change of upstream baseline.</p><p><a href="report.json">JSON</a> | <a href="runs.csv">Schedule</a> | <a href="attempts.csv">All attempts</a> | <a href="metrics.csv">Single-run metrics</a> | <a href="comparison.csv">All pairwise metrics</a></p><h2>Schedule</h2>')
$html += $rows | ConvertTo-Html -Fragment
$html += '<h2>Comparisons</h2>'
$html += $comparisons | Where-Object metric -in $focus | ConvertTo-Html -Fragment
$html += '</html>'
$html | Set-Content -Encoding UTF8 -LiteralPath (Join-Path $root 'report.html')
[pscustomobject]$summary
