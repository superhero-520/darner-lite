# Prepare independent cache/save state and collect paired R9000P runs. Drive the same route at each prompt.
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
$measure = Join-Path $PSScriptRoot 'Measure-Darner.ps1'
$compare = Join-Path $PSScriptRoot 'Compare-Darner.ps1'
foreach ($mode in ($Scenario | Select-Object -Unique)) {
    for ($pair = 1; $pair -le $Pairs; $pair++) {
        $pairDir = Join-Path $root ("{0}-{1:D2}" -f $mode,$pair)
        $order = if ($pair % 2) { 'baseline','candidate' } else { 'candidate','baseline' }
        $results = @{}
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
                if ($errorText) { break }
                if ($step -ne 'prime') { $results[$side] = $runDir }
            }
        }
        $rows = if ($results.Count -eq 2) {
            try { & $compare -Baseline $results.baseline -Candidate $results.candidate }
            catch { [pscustomobject]@{ metric='run_valid'; baseline=$null; candidate=$null; change_pct=$null; status=$_.Exception.Message } }
        } else { [pscustomobject]@{ metric='run_valid'; baseline=$results.ContainsKey('baseline'); candidate=$results.ContainsKey('candidate'); change_pct=$null; status='incomplete_pair' } }
        $rows | Select-Object @{n='scenario';e={$mode}},@{n='pair';e={$pair}},metric,baseline,candidate,change_pct,status |
            Export-Csv -LiteralPath $report -Append -NoTypeInformation -Encoding UTF8
    }
}
Write-Host "Per-pair comparison: $report"
