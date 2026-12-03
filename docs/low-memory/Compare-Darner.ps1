[CmdletBinding()]
param([Parameter(Mandatory)][string]$Baseline, [string]$Candidate)
$ErrorActionPreference = 'Stop'
Set-StrictMode -Version 2
$inv = [Globalization.CultureInfo]::InvariantCulture
function Read-Number([string]$value) {
    if ([string]::IsNullOrWhiteSpace($value)) { return $null }
    $n = [double]::Parse($value, $inv)
    if ([double]::IsNaN($n) -or [double]::IsInfinity($n) -or $n -lt 0) { throw "Invalid counter: $value" }
    return $n
}
function Get-Field($obj, $key) {
    if ($null -ne $obj -and $obj.PSObject.Properties[$key]) { return $obj.$key }
}
function Quantile($sorted, [decimal]$percent) {
    $rank = [int][Math]::Ceiling($sorted.Count * $percent / 100)
    $sorted[$rank - 1]
}
function Add-TailFps($metrics, $sorted, [int]$denominator, [string]$suffix) {
    $metrics["slowest${suffix}_fps"] = $null
    $metrics["n_slowest${suffix}"] = $null
    if ($sorted.Count -lt $denominator) { return }
    $k = [int][Math]::Ceiling($sorted.Count / $denominator)
    $totalMs = 0.0
    for ($i = $sorted.Count - $k; $i -lt $sorted.Count; $i++) { $totalMs += $sorted[$i] }
    $metrics["slowest${suffix}_fps"] = 1000 * $k / $totalMs
    $metrics["n_slowest${suffix}"] = $k
}
function Read-Run([string]$dir) {
    $meta = Get-Content -Raw -LiteralPath (Join-Path $dir 'run.json') | ConvertFrom-Json
    if (!$meta.completed) { throw "Run did not finish: $dir" }
    $from = [long]$meta.start_us
    $to = [long]$meta.end_us
    if ($to -le $from -or $to - $from -ne [long]$meta.seconds * 1000000L) { throw "Invalid run window: $dir" }
    $frames = New-Object 'Collections.Generic.List[double]'
    $inWindow = 0
    $previous = $null
    $before = $false
    $after = $false
    $invalid = 0
    $lost = 0L
    $gaps = 0L
    $m = [ordered]@{}
    $max = @('staging_mb','host_tex_copies_mb','title_copies_mb','vram_used_mb','shared_used_mb')
    $min = @('vram_budget_mb','shared_budget_mb')
    $sum = @('copies_mb','tex_uploaded_mb','copyback_mb','waited_card_ms','card_lists_ms','tex_let_go','tex_remade','dropped','tex_let_go_mb','tex_remade_mb','idle_let_go_runs','idle_let_go_ms','tex_made','alloc_failed','copies_ms','copyback_ms','prep_ms','present_call_ms','title_presents','title_in_present_ms',
        'submit_before_prep_ms','worked_ms','pipe_wait_ms','pipe_made','pipe_made_ms','pipe_loaded','pipe_loaded_ms','pipe_waits_without_pipeline','tex_refresh_ms','tex_refresh_read_mb','shader_hits','shader_misses')
    $maxFields = $null
    $sumFields = $null
    $fresh = 0
    foreach ($k in $max) { $m["peak_$k"] = $null }
    foreach ($k in $min) { $m["min_$k"] = $null }
    foreach ($k in $sum) { $m["sum_$k"] = $null }
    Import-Csv -LiteralPath (Join-Path $dir 'frames.csv') | ForEach-Object {
        $row = $_
        if ($null -eq $sumFields) {
            $sumFields = @($sum | Where-Object { $row.PSObject.Properties[$_] })
            $maxFields = @($max | Where-Object { $row.PSObject.Properties[$_] })
        }
        $at = [long]$row.unix_us
        $id = [long]$row.host_row
        if ($at -lt $from) { $before = $true }
        elseif ($at -ge $to) {
            if (!$after -and $null -ne $previous -and $id -ne $previous + 1) { $gaps++ }
            $after = $true
        } else {
            $inWindow++
            if ($id -ne $previous + 1 -or $id -eq 1) { $gaps++ }
            $lost += [long]$row.rows_lost
            if ([int]$row.present_status -notin 0,1) { $invalid++ }
            $ms = Read-Number $row.frame_ms
            if ($null -eq $ms -or $ms -le 0) { throw "Missing frame interval at row $id" }
            if ($at - $ms * 1000 -ge $from) { $frames.Add($ms) }
            $age = Read-Number $row.vram_age_ms
            $isFresh = $null -ne $age -and $age -le 2000
            if ($isFresh) { $fresh++ }
            foreach ($k in $maxFields) {
                if (!$isFresh -and $k -in 'vram_used_mb','shared_used_mb') { continue }
                $val = Read-Number $row.$k
                if ($null -ne $val -and ($null -eq $m["peak_$k"] -or $val -gt $m["peak_$k"])) { $m["peak_$k"] = $val }
            }
            if ($isFresh) {
                foreach ($k in $min) {
                    $val = Read-Number $row.$k
                    if ($null -ne $val -and ($null -eq $m["min_$k"] -or $val -lt $m["min_$k"])) { $m["min_$k"] = $val }
                }
            }
            foreach ($k in $sumFields) {
                $val = Read-Number $row.$k
                if ($null -ne $val) { $m["sum_$k"] += $val }
            }
        }
        $previous = $id
    }
    if (!$before -or !$after -or $frames.Count -eq 0 -or $gaps -or $lost -or $invalid) {
        throw "Incomplete or refused/occluded frame window in $dir (before=$before after=$after intervals=$($frames.Count) gaps=$gaps dropped_rows=$lost unsuccessful_presents=$invalid). Inspect frames.csv and memory.csv."
    }
    $frames.Sort()
    $m['first_host_present_ms'] = Get-Field $meta 'first_host_present_ms'
    $m['dedicated_mib'] = Get-Field $meta 'dedicated_mib'
    $m['ram_bytes'] = Get-Field $meta 'ram_bytes'
    $m['installed_ram_bytes'] = Get-Field $meta 'installed_ram_bytes'
    $signals = Get-Field $meta 'log_signals'
    foreach ($k in 'oom_hresult_lines','ahead_trim_lines','ahead_trim_nominal_bytes') { $m[$k] = Get-Field $signals $k }
    $m['shader_hit_pct'] = if ($null -ne $m.sum_shader_hits -and $null -ne $m.sum_shader_misses -and ($m.sum_shader_hits + $m.sum_shader_misses) -gt 0) { 100 * $m.sum_shader_hits / ($m.sum_shader_hits + $m.sum_shader_misses) }
    $m['rendered_fps'] = $inWindow / [double]$meta.seconds
    foreach ($q in 50,95,99,99.9) { $m[('p{0}_ms' -f $q.ToString($inv))] = Quantile $frames $q }
    $m['low1_fps'] = 1000 / $m['p99_ms']
    $m['low01_fps'] = 1000 / $m['p99.9_ms']
    $m['n_intervals'] = $frames.Count
    Add-TailFps $m $frames 100 '1'
    Add-TailFps $m $frames 1000 '01'
    $m['n_dxgi_fresh_rows'] = $fresh
    $m['n_memory_samples'] = 0
    foreach ($k in 'working_set_bytes','private_bytes','system_commit_bytes','system_commit_pct') { $m["peak_$k"] = $null }
    $firstCpu = $null
    $lastCpu = $null
    $m['mean_process_cpu_cores'] = $null
    Import-Csv -LiteralPath (Join-Path $dir 'memory.csv') | ForEach-Object {
        $m['n_memory_samples']++
        $ticks = Get-Field $_ 'process_cpu_ticks'
        if ($null -ne $ticks -and $ticks -ne '') {
            $lastCpu = @([long]$_.elapsed_ms, [long]$ticks)
            if ($null -eq $firstCpu) { $firstCpu = $lastCpu }
        }
        foreach ($k in 'working_set_bytes','private_bytes','system_commit_bytes','system_commit_pct') {
            if ($k -eq 'system_commit_pct') {
                $limit = Read-Number $_.system_commit_limit_bytes
                if (!$limit) { throw 'Missing system commit limit.' }
                $val = 100 * (Read-Number $_.system_commit_bytes) / $limit
            } else { $val = Read-Number $_.$k }
            if ($null -eq $val) { throw "Missing memory sample: $k" }
            if ($null -eq $m["peak_$k"] -or $val -gt $m["peak_$k"]) { $m["peak_$k"] = $val }
        }
    }
    if ($m['n_memory_samples'] -lt 1) { throw "Empty memory sample file in $dir" }
    if ($null -ne $firstCpu -and $lastCpu[0] -gt $firstCpu[0] -and $lastCpu[1] -ge $firstCpu[1]) {
        $m.mean_process_cpu_cores = ($lastCpu[1] - $firstCpu[1]) / (10000.0 * ($lastCpu[0] - $firstCpu[0]))
    }
    $m['n_gpu_engine_samples'] = 0
    $m['peak_process_engine_pct'] = $null
    $engineFile = Join-Path $dir 'gpu-engines.csv'
    if (Test-Path -LiteralPath $engineFile -PathType Leaf) {
        Import-Csv -LiteralPath $engineFile | ForEach-Object {
            if ($_.status -ne 'observed' -or [long]$_.from_us -lt $from -or [long]$_.unix_us -gt $to) { return }
            $value = Read-Number $_.util_pct
            if ($null -eq $value -or $value -gt 100) { throw 'Invalid engine utilization.' }
            $m.n_gpu_engine_samples++
            if ($null -eq $m.peak_process_engine_pct -or $value -gt $m.peak_process_engine_pct) { $m.peak_process_engine_pct = $value }
        }
    }
    return @{meta=$meta; metrics=$m}
}
$a = Read-Run $Baseline
if (!$Candidate) { [pscustomobject]$a.metrics; return }
$b = Read-Run $Candidate
foreach ($key in 'scene','seconds','warmup','cap_mib','console','dlss','framegen','gpu_drivers','adapter','os','resolution','rt','texture','fps_cap','output_pixels','effective') {
    if (((Get-Field $a.meta $key) -join '|') -cne ((Get-Field $b.meta $key) -join '|')) { throw "Run parameters differ: $key" }
}
# Older run.json files describe a single run and lack hardware capacity values.
# Report missing capacity measurements in the table. Reject known mismatches.
$scenarioA = Get-Field $a.meta 'scenario'; $scenarioB = Get-Field $b.meta 'scenario'
if (!$scenarioA) { $scenarioA = 'single' }; if (!$scenarioB) { $scenarioB = 'single' }
if ($scenarioA -ne $scenarioB) { throw 'Run parameters differ: scenario' }
foreach ($key in 'dedicated_mib','ram_bytes','installed_ram_bytes') {
    $left = Get-Field $a.meta $key; $right = Get-Field $b.meta $key
    if ($null -ne $left -and $null -ne $right -and $left -ne $right) { throw "Run parameters differ: $key" }
}
foreach ($k in $a.metrics.Keys) {
    $base = $a.metrics[$k]
    $new = $b.metrics[$k]
    $delta = if ($null -ne $base -and $null -ne $new -and $base -ne 0) { [math]::Round(100 * ($new - $base) / $base, 2) }
    $status = if ($null -eq $base -and $null -eq $new) { 'missing_both' } elseif ($null -eq $base) { 'missing_baseline' } elseif ($null -eq $new) { 'missing_candidate' } else { 'observed' }
    [pscustomobject]@{ metric=$k; baseline=$base; candidate=$new; change_pct=$delta; status=$status }
}
