# Synthetic host frame rows only. Runs without Darner, Windows or a GPU.
$ErrorActionPreference = 'Stop'
$dir = Join-Path ([IO.Path]::GetTempPath()) ([guid]::NewGuid().ToString())
$null = New-Item -ItemType Directory -Path $dir
$meta = @{ scene='fixture'; seconds=1; warmup=30; cap_mib=0; console='series-s'; dlss='off'; framegen='off';
    gpu_drivers=@('fixture'); adapter='fixture'; os='fixture'; resolution='series-s'; rt='default'; texture='full'; fps_cap=1000; output_pixels='1920x1080'; effective=@('fixture'); build_sha256='fixture'; start_us=1000000; end_us=2000000; completed=$true }
function Save-Meta($value, $folder) { $value | ConvertTo-Json | Set-Content -LiteralPath (Join-Path $folder 'run.json') }
$times = 900000,1100000,1200000,1300000,1800000,2000000
try {
    Save-Meta $meta $dir
    $rows = @(for ($i=0; $i -lt $times.Count; $i++) {
        $ms = if ($i -gt 0) { ($times[$i]-$times[$i-1])/1000 } else { 5 }
        $age = if ($i -eq 2) { 8000 } else { 32 }
        [pscustomobject]@{unix_us=$times[$i];host_row=($i+1);rows_lost=0;present_status=0;frame_ms=$ms;
            vram_age_ms=$age;vram_used_mb=$(if ($age -gt 2000) { 999 } else { 888 });vram_budget_mb=950;
            shared_used_mb=0;shared_budget_mb=2048;staging_mb=1;host_tex_copies_mb=2;copies_mb='1.2';
            tex_uploaded_mb='0.25';copyback_mb=0;waited_card_ms=2;card_lists_ms='';tex_let_go=0;tex_remade=0;dropped=0}
    })
    $frameFile = Join-Path $dir 'frames.csv'
    $rows | Export-Csv -NoTypeInformation -LiteralPath $frameFile
    'elapsed_ms,working_set_bytes,private_bytes,system_commit_bytes,system_commit_limit_bytes','0,200,300,400,500' |
        Set-Content -LiteralPath (Join-Path $dir 'memory.csv')
    $cmp = Join-Path $PSScriptRoot 'Compare-Darner.ps1'
    $a = & $cmp $dir
    if ($a.n_intervals -ne 3 -or $a.rendered_fps -ne 4 -or $a.p50_ms -ne 100 -or $a.p99_ms -ne 500 -or
        $a.low1_fps -ne 2 -or $a.peak_vram_used_mb -ne 888 -or $a.peak_shared_used_mb -ne 0 -or
        $a.peak_system_commit_pct -ne 80 -or $null -ne $a.sum_card_lists_ms -or $a.sum_copies_mb -ne 4.8) { throw 'Bad summary.' }
    $identical = @(& $cmp $dir $dir | Where-Object { $null -ne $_.change_pct -and $_.change_pct -ne 0 })
    if ($identical.Count) { throw 'Bad identical A/B comparison.' }
    $other = Join-Path $dir 'other'
    $null = New-Item -ItemType Directory -Path $other
    Copy-Item -LiteralPath $frameFile,(Join-Path $dir 'memory.csv') -Destination $other
    $meta.scene='other scene'; Save-Meta $meta $other
    try { & $cmp $dir $other; throw 'Mixed scenes were accepted.' } catch { if ($_.Exception.Message -notlike '*Run parameters differ*') { throw } }
    $rows | Where-Object host_row -ne 3 | Export-Csv -NoTypeInformation -LiteralPath $frameFile
    try { & $cmp $dir; throw 'Row gap was accepted.' } catch { if ($_.Exception.Message -notlike '*Incomplete or refused*') { throw } }
    Write-Host 'PASS: frame percentiles, time window, stale/missing counters, comparison, row gaps and scene mismatch.'
} finally { Remove-Item -LiteralPath $dir -Recurse -Force }
