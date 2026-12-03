# Synthetic host frame rows only. Runs without Darner, Windows or a GPU.
$ErrorActionPreference = 'Stop'
$dir = Join-Path ([IO.Path]::GetTempPath()) ([guid]::NewGuid().ToString())
$null = New-Item -ItemType Directory -Path $dir
$meta = @{ scene='fixture'; seconds=1; warmup=30; cap_mib=0; console='series-s'; dlss='off'; framegen='off';
    gpu_drivers=@('fixture'); adapter='fixture'; os='fixture'; resolution='series-s'; rt='default'; texture='full'; fps_cap=1000; output_pixels='1920x1080'; effective=@('fixture'); build_sha256='fixture'; start_us=1000000; end_us=2000000; completed=$true }
function Save-Meta($value, $folder) { $value | ConvertTo-Json | Set-Content -LiteralPath (Join-Path $folder 'run.json') }
function Measure-Outliers([int]$n) {
    # Two slow intervals early in the window; the rest take 10 ms.
    & {
        'unix_us,host_row,rows_lost,present_status,frame_ms,vram_age_ms'
        $at = $meta.start_us
        "$($at - 1000),1,0,0,1,"
        "$at,2,0,0,1,"
        for ($i = 1; $i -le $n; $i++) {
            $ms = if ($i -eq 2) { 1010 } elseif ($i -eq 3) { 110 } else { 10 }
            $at += 1000 * $ms
            "$at,$($i + 2),0,0,$ms,"
        }
        "$($meta.end_us),$($n + 3),0,0,$(($meta.end_us - $at) / 1000),"
    } | Set-Content -LiteralPath $frameFile
    & $cmp $dir
}
$times = 900000,1100000,1200000,1300000,1800000,2000000
try {
    $log = Join-Path $dir 'synthetic.log'
    @('1970-01-01T00:00:00Z INFO host: host device on the card the monitor is on adapter=Test Laptop GPU own_memory_mb=6144',
      '1970-01-01T00:00:00Z WARN host: synthetic (0x8007000E)',
      '1970-01-01T00:00:00Z INFO host: presenting to a window width=1920 height=1080',
      '1970-01-01T00:00:01Z WARN host: synthetic E_OUTOFMEMORY (0x8007000e)',
      '1970-01-01T00:00:01Z INFO host: text mentioning E_OUTOFMEMORY',
      '1970-01-01T00:00:01Z INFO ahead: idle buffers of 64 KiB made ahead released under critical commit pressure shared=3 card=5',
      '1970-01-01T00:00:02Z WARN host: synthetic E_OUTOFMEMORY',
      '1970-01-01T00:00:03Z INFO host: presenting to a window width=2560 height=1440') | Set-Content -LiteralPath $log
    $signals = & "$PSScriptRoot/Read-DarnerMemoryLog.ps1" $log $meta.start_us $meta.end_us
    if ($signals.oom_hresult_lines -ne 1 -or $signals.ahead_trim_nominal_bytes -ne 524288 -or $signals.ahead_trim_lines -ne 1 -or
        $signals.adapter -ne 'Test Laptop GPU' -or $signals.dedicated_mib -ne 6144 -or $signals.output_pixels -ne '1920x1080' -or $signals.resized) { throw 'Bad measured log window.' }
    $noLog = & "$PSScriptRoot/Read-DarnerMemoryLog.ps1" (Join-Path $dir 'absent') $meta.start_us $meta.end_us
    if ($null -ne $noLog.oom_hresult_lines -or $null -ne $noLog.dedicated_mib) { throw 'Missing log treated as evidence.' }
    $meta.log_signals = $signals; $meta.dedicated_mib = $signals.dedicated_mib; $meta.ram_bytes = 16GB
    Save-Meta $meta $dir
    $rows = @(for ($i=0; $i -lt $times.Count; $i++) {
        $ms = if ($i -gt 0) { ($times[$i]-$times[$i-1])/1000 } else { 5 }
        $age = if ($i -eq 2) { 8000 } else { 32 }
        [pscustomobject]@{unix_us=$times[$i];host_row=($i+1);rows_lost=0;present_status=0;frame_ms=$ms;
            vram_age_ms=$age;vram_used_mb=$(if ($age -gt 2000) { 999 } else { 888 });vram_budget_mb=950;
            shared_used_mb=0;shared_budget_mb=2048;staging_mb=1;host_tex_copies_mb=2;copies_mb='1.2';
            tex_uploaded_mb='0.25';copyback_mb=0;waited_card_ms=2;card_lists_ms='';tex_let_go=0;tex_remade=0;dropped=0;tex_let_go_mb='1.5';alloc_failed=''}
    })
    $frameFile = Join-Path $dir 'frames.csv'
    $rows | Export-Csv -NoTypeInformation -LiteralPath $frameFile
    $engineFile = Join-Path $dir 'gpu-engines.csv'
    'from_us,unix_us,status,util_pct','950000,1200000,observed,99','1000000,1300000,observed,60','1000000,1300000,observed,70','1200000,1500000,invalid_delta,','1700000,2100000,observed,92' |
        Set-Content -LiteralPath $engineFile
    'elapsed_ms,working_set_bytes,private_bytes,system_commit_bytes,system_commit_limit_bytes,process_cpu_ticks','0,200,300,400,500,200','400,200,300,400,500,8000200' |
        Set-Content -LiteralPath (Join-Path $dir 'memory.csv')
    $cmp = Join-Path $PSScriptRoot 'Compare-Darner.ps1'
    $a = & $cmp $dir
    if ($a.n_gpu_engine_samples -ne 2 -or $a.peak_process_engine_pct -ne 70 -or $a.mean_process_cpu_cores -ne 2) { throw 'Invalid process engine/CPU summary.' }
    Remove-Item -LiteralPath $engineFile
    $legacy = & $cmp $dir
    if ($null -ne $legacy.peak_process_engine_pct -or $legacy.n_gpu_engine_samples -ne 0) { throw 'Legacy run reported GPU utilization.' }
    if ($a.n_intervals -ne 3 -or $a.rendered_fps -ne 4 -or $a.p50_ms -ne 100 -or $a.p99_ms -ne 500 -or
        $a.low1_fps -ne 2 -or $a.peak_vram_used_mb -ne 888 -or $a.peak_shared_used_mb -ne 0 -or
        $a.peak_system_commit_pct -ne 80 -or $null -ne $a.sum_card_lists_ms -or $a.sum_copies_mb -ne 4.8 -or $a.sum_tex_let_go_mb -ne 6 -or $null -ne $a.sum_alloc_failed -or
        $a.oom_hresult_lines -ne 1 -or $a.ram_bytes -ne 16GB -or $a.dedicated_mib -ne 6144) { throw 'Bad summary.' }
    $same = @(& $cmp $dir $dir)
    if (($same | Where-Object metric -eq sum_alloc_failed).status -ne 'missing_both' -or ($same | Where-Object metric -eq sum_waited_card_ms).status -ne 'observed') { throw 'Unavailable and measured counters were conflated.' }
    $identical = @($same | Where-Object { $null -ne $_.change_pct -and $_.change_pct -ne 0 })
    if ($identical.Count) { throw 'Bad identical A/B comparison.' }
    $other = Join-Path $dir 'other'
    $null = New-Item -ItemType Directory -Path $other
    Copy-Item -LiteralPath $frameFile,(Join-Path $dir 'memory.csv') -Destination $other
    $meta.ram_bytes=8GB; Save-Meta $meta $other
    try { & $cmp $dir $other; throw 'Mixed memory sizes were accepted.' } catch { if ($_.Exception.Message -notlike '*Run parameters differ: ram_bytes*') { throw } }
    $meta.ram_bytes=16GB; $meta.scene='other scene'; Save-Meta $meta $other
    try { & $cmp $dir $other; throw 'Mixed scenes were accepted.' } catch { if ($_.Exception.Message -notlike '*Run parameters differ*') { throw } }
    $rows | Where-Object host_row -ne 3 | Export-Csv -NoTypeInformation -LiteralPath $frameFile
    try { & $cmp $dir; throw 'Row gap was accepted.' } catch { if ($_.Exception.Message -notlike '*Incomplete or refused*') { throw } }
    $meta.seconds = 15; $meta.end_us = $meta.start_us + 15000000
    Save-Meta $meta $dir
    $small = Measure-Outliers 99
    if ($small.n_intervals -ne 99 -or $null -ne $small.slowest1_fps -or $null -ne $small.n_slowest1) { throw '1% tail reported below 100 intervals.' }
    $hundred = Measure-Outliers 100
    if ($hundred.n_slowest1 -ne 1 -or $hundred.slowest1_fps -ne 1000.0/1010) { throw 'Single worst interval at n=100 was lost.' }
    $short = Measure-Outliers 999
    if ($short.n_slowest1 -ne 10 -or $null -ne $short.slowest01_fps -or $null -ne $short.n_slowest01) { throw 'Incorrect tail coverage at n=999.' }
    Copy-Item -LiteralPath $frameFile,(Join-Path $dir 'run.json') -Destination $other -Force
    $full = Measure-Outliers 1000
    if ($full.p99_ms -ne 10 -or $full.'p99.9_ms' -ne 110 -or
        $full.low1_fps -ne 100 -or $full.low01_fps -ne 1000.0/110) { throw 'Wrong nearest-rank percentile at n=1000.' }
    if ($full.n_slowest1 -ne 10 -or $full.slowest1_fps -ne 10000.0/1200 -or
        $full.n_slowest01 -ne 1 -or $full.slowest01_fps -ne 1000.0/1010) { throw 'Wrong percentile or tail-mean FPS at n=1000.' }
    $rounded = Measure-Outliers 1001
    if ($rounded.n_slowest1 -ne 11 -or $rounded.slowest1_fps -ne 11000.0/1210 -or
        $rounded.n_slowest01 -ne 2 -or $rounded.slowest01_fps -ne 2000.0/1120) { throw 'Fractional tails did not include exactly ceil(n * tail fraction) intervals.' }
    $tailPair = & $cmp $other $dir | Where-Object metric -eq 'slowest01_fps'
    if ($tailPair.status -ne 'missing_baseline' -or $null -ne $tailPair.change_pct -or
        $null -ne $tailPair.baseline -or $tailPair.candidate -ne $rounded.slowest01_fps) { throw 'A missing tail on one side produced a paired comparison.' }
    Write-Host 'PASS: frame percentiles, tail-mean lows and sample thresholds, stale/missing counters, OOM/trim log windows, physical memory and scene mismatch, row gaps.'
} finally { Remove-Item -LiteralPath $dir -Recurse -Force }
