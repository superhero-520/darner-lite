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
function Quantile($sorted, [double]$q) { $sorted[[int][Math]::Ceiling($sorted.Count * $q) - 1] }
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
    $max = @('staging_mb','host_tex_copies_mb','vram_used_mb','shared_used_mb')
    $min = @('vram_budget_mb','shared_budget_mb')
    $sum = @('copies_mb','tex_uploaded_mb','copyback_mb','waited_card_ms','card_lists_ms','tex_let_go','tex_remade','dropped')
    $fresh = 0
    foreach ($k in $max) { $m["peak_$k"] = $null }
    foreach ($k in $min) { $m["min_$k"] = $null }
    foreach ($k in $sum) { $m["sum_$k"] = $null }
    Import-Csv -LiteralPath (Join-Path $dir 'frames.csv') | ForEach-Object {
        $row = $_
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
            foreach ($k in $max) {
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
            foreach ($k in $sum) {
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
    $m['rendered_fps'] = $inWindow / [double]$meta.seconds
    foreach ($q in 50,95,99,99.9) { $m[('p{0}_ms' -f $q.ToString($inv))] = Quantile $frames ($q / 100) }
    $m['low1_fps'] = 1000 / $m['p99_ms']
    $m['low01_fps'] = 1000 / $m['p99.9_ms']
    $m['n_intervals'] = $frames.Count
    $m['n_dxgi_fresh_rows'] = $fresh
    $m['n_memory_samples'] = 0
    foreach ($k in 'working_set_bytes','private_bytes','system_commit_bytes','system_commit_pct') { $m["peak_$k"] = $null }
    Import-Csv -LiteralPath (Join-Path $dir 'memory.csv') | ForEach-Object {
        $m['n_memory_samples']++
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
    return @{meta=$meta; metrics=$m}
}
$a = Read-Run $Baseline
if (!$Candidate) { [pscustomobject]$a.metrics; return }
$b = Read-Run $Candidate
foreach ($key in 'scene','seconds','warmup','cap_mib','console','dlss','framegen','gpu_drivers','adapter','os','resolution','rt','texture','fps_cap','output_pixels','effective') {
    if (($a.meta.$key -join '|') -cne ($b.meta.$key -join '|')) { throw "Run parameters differ: $key" }
}
foreach ($k in $a.metrics.Keys) {
    $base = $a.metrics[$k]
    $new = $b.metrics[$k]
    $delta = if ($null -ne $base -and $null -ne $new -and $base -ne 0) { [math]::Round(100 * ($new - $base) / $base, 2) }
    [pscustomobject]@{ metric=$k; baseline=$base; candidate=$new; change_pct=$delta }
}
