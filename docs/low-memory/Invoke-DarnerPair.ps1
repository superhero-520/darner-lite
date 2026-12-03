# Prepare independent cache/save state and collect paired Windows hardware runs. Drive the same route at each prompt.
[CmdletBinding()]
param(
    [Parameter(Mandatory)][string]$Baseline, [Parameter(Mandatory)][string]$Candidate,
    [Parameter(Mandatory)][string]$GameExe, [Parameter(Mandatory)][string]$SeedData,
    [Parameter(Mandatory)][string]$Out, [Parameter(Mandatory)][string]$Scene,
    [Parameter(Mandatory)][ValidateSet('cold','warm','transition','soak')][string[]]$Scenario,
    [Parameter(Mandatory)][ValidateSet('series-s','series-x')][string]$Console,
    [Parameter(Mandatory)][ValidateSet('off','dlaa','quality','balanced','performance','ultraperformance')][string]$Dlss,
    [ValidateRange(1,50)][int]$Pairs = 1, [ValidateRange(10,86400)][int]$Seconds = 180,
    [ValidateRange(60,86400)][int]$SoakSeconds = 3600, [ValidateRange(5,3600)][int]$Warmup = 30,
    [ValidateSet('1440','1080to1440','4k')][string]$SeriesXResolution = '1440',
    [ValidateSet('default','hardware','software','off')][string]$RayTracing = 'default',
    [ValidateSet('full','high','medium','half','low')][string]$TextureQuality = 'full',
    [ValidateRange(1,1000)][int]$FpsCap = 1000, [ValidateSet(0,4096,6144,8192)][int]$BudgetMiB = 0,
    [string]$ExpectedGpu, [ValidateSet(0,4,6,8)][int]$ExpectedVramGiB = 0, [ValidateRange(0,1024)][int]$ExpectedRamGiB = 0,
    [ValidatePattern('^[1-9]\d*x[1-9]\d*$')][string]$ObservedOutput
)
$ErrorActionPreference = 'Stop'
# Render the same per-pair rows exported to CSV. No paths into a run, save or cache are needed.
function Format-Value($value, $divisor = 1) {
    if ($null -eq $value -or "$value" -eq '') { return 'n/a' }
    ([double]$value / $divisor).ToString('G7', [Globalization.CultureInfo]::InvariantCulture)
}
function Write-PairSection($mode, $pair, $rows, $failures) {
    "<h2>$mode / pair $pair</h2>"
    $byMetric = @{}
    foreach ($row in $rows) { $byMetric[$row.metric] = $row }
    if ($byMetric.ContainsKey('run_valid')) {
        '<p><strong>Pair unavailable.</strong> ' + [Net.WebUtility]::HtmlEncode($byMetric.run_valid.status) + '</p>'
        foreach ($reason in $failures) { '<p>' + [Net.WebUtility]::HtmlEncode($reason) + '</p>' }
        return
    }
    $labels = [ordered]@{
        rendered_fps='Raw rendered FPS'; low1_fps='1% low from P99 (FPS)'; low01_fps='0.1% low from P99.9 (FPS)'
        slowest1_fps='Slowest 1% by mean frame time (FPS)'; n_slowest1='Intervals in slowest 1%'
        slowest01_fps='Slowest 0.1% by mean frame time (FPS)'; n_slowest01='Intervals in slowest 0.1%'
        p50_ms='P50 frame time (ms)'; p95_ms='P95 frame time (ms)'; p99_ms='P99 frame time (ms)'; 'p99.9_ms'='P99.9 frame time (ms)'
        n_intervals='Complete frame intervals'; first_host_present_ms='Startup to first host Present (ms)'
        peak_vram_used_mb='Peak DXGI Local usage (MB)'; min_vram_budget_mb='Minimum DXGI Local budget (MB)'
        peak_shared_used_mb='Peak DXGI Non-Local usage (MB)'; min_shared_budget_mb='Minimum DXGI Non-Local budget (MB)'; n_dxgi_fresh_rows='Rows with fresh DXGI readings'
        peak_working_set_bytes='Peak process working set (MiB)'; peak_private_bytes='Peak process private bytes (MiB)'
        n_memory_samples='Process/system memory samples'; peak_system_commit_bytes='Peak system commit (MiB)'; peak_system_commit_pct='Peak system commit (%)'
        sum_copies_mb='Title-to-host copies (MB)'; sum_tex_uploaded_mb='Texture uploads (MB)'; sum_copyback_mb='Copyback (MB)'
        sum_waited_card_ms='Fence wait (ms)'; oom_hresult_lines='OOM warning/error log lines'
    }
    '<table><thead><tr><th>Metric</th><th>Baseline</th><th>Candidate</th><th>Change</th><th>Coverage</th></tr></thead><tbody>'
    $missing = [pscustomobject]@{ baseline=$null; candidate=$null; change_pct=$null; status='missing_both' }
    foreach ($key in $labels.Keys) {
        $row = if ($byMetric.ContainsKey($key)) { $byMetric[$key] } else { $missing }
        $divisor = if ($key.EndsWith('_bytes')) { 1MB } else { 1 }
        $a = Format-Value $row.baseline $divisor
        $b = Format-Value $row.candidate $divisor
        $delta = if ($null -ne $row.change_pct) { (Format-Value $row.change_pct) + '%' } else { 'n/a' }
        $status = [Net.WebUtility]::HtmlEncode($row.status.Replace('_',' '))
        "<tr><th scope='row'>$($labels[$key])</th><td>$a</td><td>$b</td><td>$delta</td><td>$status</td></tr>"
    }
    '</tbody></table>'
}

$bins = @{baseline=(Get-Item -LiteralPath $Baseline).FullName; candidate=(Get-Item -LiteralPath $Candidate).FullName}
$seed = Get-Item -LiteralPath $SeedData
$root = $ExecutionContext.SessionState.Path.GetUnresolvedProviderPathFromPSPath($Out)
if (!$seed.PSIsContainer -or (Test-Path -LiteralPath $root)) { throw 'Use a seed directory and a new output directory.' }
for ($p = [IO.DirectoryInfo]$root; $null -ne $p; $p = $p.Parent) {
    if ($p.FullName -eq $seed.FullName -or ($p.Exists -and ($p.Attributes -band [IO.FileAttributes]::ReparsePoint))) {
        throw 'Use an output directory outside the seed, without directory links in its path.'
    }
    $dotgit = Join-Path $p.FullName '.git'
    if ((Test-Path -LiteralPath $dotgit -PathType Leaf) -or (Test-Path -LiteralPath (Join-Path $dotgit 'HEAD'))) { throw 'Choose an output directory outside a checkout.' }
}
if (($seed.Attributes -band [IO.FileAttributes]::ReparsePoint) -or (Get-ChildItem -LiteralPath $seed.FullName -Recurse -Force -Attributes ReparsePoint | Select-Object -First 1)) {
    throw 'Choose a local seed without reparse points so that the private copies cannot point back into live saves.'
}
$common = @{ GameExe=(Get-Item -LiteralPath $GameExe).FullName; Scene=$Scene; Console=$Console; Dlss=$Dlss;
    SeriesXResolution=$SeriesXResolution; RayTracing=$RayTracing; TextureQuality=$TextureQuality; FpsCap=$FpsCap; Warmup=$Warmup;
    BudgetMiB=$BudgetMiB; ExpectedGpu=$ExpectedGpu; ExpectedVramGiB=$ExpectedVramGiB; ExpectedRamGiB=$ExpectedRamGiB }
if ($ObservedOutput) { $common.ObservedOutput = $ObservedOutput }
$null = New-Item -ItemType Directory -Path $root
$report = Join-Path $root 'comparison.csv'
$runs = Join-Path $root 'runs.csv'
$html = Join-Path $root 'comparison.html'
$sceneName = [Net.WebUtility]::HtmlEncode($Scene)
@"
<!doctype html><html lang="en"><head><meta charset="utf-8"><title>Darner paired runs</title>
<style>body{font:1em system-ui,sans-serif;max-width:64em;margin:2em auto;padding:0 1em}table{border-collapse:collapse;margin-bottom:2em}th,td{padding:.25em .8em;border:1px solid #aaa;text-align:right;font-variant-numeric:tabular-nums}th:first-child,td:last-child{text-align:left}</style></head><body>
<h1>Darner paired runs</h1><p><strong>Scene</strong> $sceneName</p>
<p>Raw FPS counts rendered host Presents during the measurement window with frame generation off.
Percentile lows use 1000 / P99 and 1000 / P99.9, with nearest-rank frame times in milliseconds.
Slowest-frame lows use 1000 divided by the mean duration of the longest 1% or 0.1% of complete intervals.
For n complete intervals the tail count is rounded up; each low needs at least 100 or 1000 intervals respectively.
Change is relative to the baseline. A zero baseline or missing measurement leaves change unavailable.</p>
<p>Copy volumes and CPU thread time waiting on GPU fences are totals for the window.
<a href="comparison.csv">All measured metrics</a> &middot; <a href="runs.csv">Run status and warm-up passes</a></p>
"@ | Set-Content -LiteralPath $html -Encoding UTF8
$measure = Join-Path $PSScriptRoot 'Measure-Darner.ps1'
$compare = Join-Path $PSScriptRoot 'Compare-Darner.ps1'
foreach ($mode in ($Scenario | Select-Object -Unique)) {
    for ($pair = 1; $pair -le $Pairs; $pair++) {
        $pairDir = Join-Path $root ("{0}-{1:D2}" -f $mode,$pair)
        $order = if ($pair % 2) { 'baseline','candidate' } else { 'candidate','baseline' }
        $results = @{}
        $failures = @()
        foreach ($side in $order) {
            # Every pair starts with two empty engine caches. Warm primes the measured cache on the same executable.
            $cache = Join-Path $pairDir "$side-cache"
            $steps = if ($mode -eq 'warm') { 'prime','warm' } else { $mode }
            foreach ($step in $steps) {
                $state = Join-Path $pairDir "$side-$step-state"
                $data = New-Item -ItemType Directory -Path (Join-Path $state 'data') -Force
                Get-ChildItem -LiteralPath $seed.FullName -Force | ForEach-Object { Copy-Item -LiteralPath $_.FullName -Destination $data.FullName -Recurse }
                $runDir = Join-Path $pairDir "$side-$step"
                $length = if ($step -eq 'soak') { $SoakSeconds } else { $Seconds }
                Write-Host "Pair $pair $side / $step / $Scene / $length s. Restore focus after the checkpoint prompt."
                if ($step -eq 'transition') { Write-Host 'During the window repeat the same predetermined scene changes on both builds.' }
                $errorText = $null
                try { & $measure @common -Darner $bins[$side] -Scenario $step -TestHome $state -CacheDir $cache -Out $runDir -Seconds $length | Out-Host }
                catch { $errorText = $_.Exception.Message; Write-Warning "$side/$step incomplete: $errorText" }
                $meta = $null
                $metaPath = Join-Path $runDir 'run.json'
                if (Test-Path -LiteralPath $metaPath) { $meta = Get-Content -Raw -LiteralPath $metaPath | ConvertFrom-Json }
                [pscustomobject]@{ scenario=$mode; pair=$pair; side=$side; step=$step; completed=(!$errorText); exit_code=$meta.exit_code;
                    adapter=$meta.adapter; dedicated_mib=$meta.dedicated_mib; ram_bytes=$meta.ram_bytes; installed_ram_bytes=$meta.installed_ram_bytes; output_pixels=$meta.output_pixels;
                    oom_hresult_lines=$meta.log_signals.oom_hresult_lines; detail=$errorText } | Export-Csv -LiteralPath $runs -Append -NoTypeInformation -Encoding UTF8
                if ($errorText) { $failures += "${side}/${step}: $errorText"; break }
                if ($step -ne 'prime') { $results[$side] = $runDir }
            }
        }
        $rows = if ($results.Count -eq 2) {
            try { & $compare -Baseline $results.baseline -Candidate $results.candidate }
            catch { [pscustomobject]@{ metric='run_valid'; baseline=$null; candidate=$null; change_pct=$null; status=$_.Exception.Message } }
        } else { [pscustomobject]@{ metric='run_valid'; baseline=$results.ContainsKey('baseline'); candidate=$results.ContainsKey('candidate'); change_pct=$null; status='incomplete_pair' } }
        $rows | Select-Object @{n='scenario';e={$mode}},@{n='pair';e={$pair}},metric,baseline,candidate,change_pct,status |
            Export-Csv -LiteralPath $report -Append -NoTypeInformation -Encoding UTF8
        Write-PairSection $mode $pair $rows $failures | Add-Content -LiteralPath $html -Encoding UTF8
    }
}
'</body></html>' | Add-Content -LiteralPath $html -Encoding UTF8
Write-Host "Per-pair comparison: $html ($report)"
