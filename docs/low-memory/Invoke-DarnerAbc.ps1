# One local campaign. No save, binary, cache or capture is uploaded.
[CmdletBinding()]
param([Parameter(Mandatory)][string]$Source, [Parameter(Mandatory)][string]$Out,
    [Parameter(Mandatory)][string]$GameExe, [Parameter(Mandatory)][string]$SeedData,
    [Parameter(Mandatory)][string]$Scene, [Parameter(Mandatory)][ValidateSet('series-s','series-x')][string]$Console,
    [Parameter(Mandatory)][ValidateSet('off','dlaa','quality','balanced','performance','ultraperformance')][string]$Dlss,
    [ValidateSet('Quick','Long')][string]$Profile='Quick',
    [ValidateSet('cold','warm','transition','soak')][string[]]$Scenario,
    [ValidateRange(1,50)][int]$Rounds=1, [ValidateRange(10,86400)][int]$Seconds=60,
    [ValidateRange(60,86400)][int]$SoakSeconds=3600, [ValidateRange(5,3600)][int]$Warmup=15,
    [hashtable]$MeasureOptions=@{}, [string]$ReviewSource, [string]$Archive,
    [switch]$Resume, [switch]$RetryFailed, [ValidateRange(1,10000)][int]$MaxNewRuns=10000)
$ErrorActionPreference = 'Stop'
function Json($file, $value) {
    $temp="$file.$([guid]::NewGuid().ToString('N')).tmp"
    $value | ConvertTo-Json -Depth 12 | Set-Content -LiteralPath $temp -Encoding UTF8
    [IO.File]::Move($temp,$file)
}
function Text-Hash([string]$s) {
    $hash = [Security.Cryptography.SHA256]::Create()
    try { [BitConverter]::ToString($hash.ComputeHash([Text.Encoding]::UTF8.GetBytes($s))).Replace('-','') }
    finally { $hash.Dispose() }
}
function Protect-Location($path) {
    for ($p=[IO.DirectoryInfo]$path; $null -ne $p; $p=$p.Parent) {
        $dotgit=Join-Path $p.FullName '.git'
        if ($p.Exists -and (($p.Attributes -band [IO.FileAttributes]::ReparsePoint) -or (Test-Path -LiteralPath $dotgit -PathType Leaf) -or (Test-Path -LiteralPath (Join-Path $dotgit 'HEAD')))) { throw "Choose an ordinary directory outside a checkout: $path" }
    }
}
$root = $ExecutionContext.SessionState.Path.GetUnresolvedProviderPathFromPSPath($Out)
$seed = Get-Item -LiteralPath $SeedData
$title = Get-Item -LiteralPath $GameExe
if (!$seed.PSIsContainer -or $title.PSIsContainer) { throw 'SeedData must be a save directory and GameExe a file.' }
Protect-Location $root
Protect-Location $seed.FullName
$prefix = $seed.FullName.TrimEnd('\','/') + [IO.Path]::DirectorySeparatorChar
if ($title.FullName.StartsWith($prefix,[StringComparison]::OrdinalIgnoreCase) -or $root -eq $seed.FullName -or $root.StartsWith($prefix,[StringComparison]::OrdinalIgnoreCase)) { throw 'Keep output and the game outside the save seed.' }
if (!$Resume -and (Test-Path -LiteralPath $root)) { throw 'Choose a new Out directory or use -Resume with the original parameters.' }
if ($RetryFailed -and !$Resume) { throw '-RetryFailed needs -Resume.' }
$marker = Join-Path $root 'abc-version.txt'
if ($Resume) {
    if (!(Test-Path -LiteralPath $marker) -or (Get-Content -LiteralPath $marker -TotalCount 1) -cne 'darner-abc-1') { throw 'No compatible campaign exists here.' }
} else {
    $null = New-Item -ItemType Directory -Path $root -ErrorAction Stop
    'darner-abc-1' | Set-Content -LiteralPath $marker -Encoding ascii
}
$lock = [IO.File]::Open((Join-Path $root 'campaign.lock'),[IO.FileMode]::OpenOrCreate,[IO.FileAccess]::ReadWrite,[IO.FileShare]::None)
try {
    if (!$Scenario) { $Scenario = if ($Profile -eq 'Long') { 'cold','warm','transition','soak' } else { 'cold' } }
    $Scenario = @($Scenario | Select-Object -Unique)
    $settings = [ordered]@{ Scene=$Scene; Console=$Console; Dlss=$Dlss; Warmup=$Warmup }
    foreach ($key in ($MeasureOptions.Keys | Sort-Object)) {
        if ($key -notin 'SeriesXResolution','RayTracing','TextureQuality','FpsCap','ObservedOutput','BudgetMiB','ExpectedGpu','ExpectedVramGiB','ExpectedRamGiB') { throw "Unknown measurement option: $key" }
        $settings[$key] = $MeasureOptions[$key]
    }
    $inventory = @(Get-ChildItem -LiteralPath $seed.FullName -Recurse -Force | Sort-Object FullName | ForEach-Object {
        if ($_.Attributes -band [IO.FileAttributes]::ReparsePoint) { throw 'Save seed includes a link; use a standalone copy.' }
        $digest = if ($_.PSIsContainer) { 'dir' } else { (Get-FileHash -LiteralPath $_.FullName).Hash }
        [ordered]@{ relative=$_.FullName.Substring($prefix.Length); digest=$digest }
    })
    $build = & "$PSScriptRoot/Build-DarnerAbc.ps1" -Source $Source -Out (Join-Path $root 'build') -ReviewSource $ReviewSource -Archive $Archive -ExpectedGpu $settings.ExpectedGpu -ExpectedRamGiB ([int]$settings.ExpectedRamGiB)
    $sides = [ordered]@{}
    foreach ($side in 'A','B','C') {
        $item = $build.sides[$side]
        $sides[$side] = [ordered]@{ revision=$item.revision; head=$item.head; gpuTree=$item.gpuTree; sha256=$item.sha256 }
    }
    if ($env:OS -eq 'Windows_NT') {
        $images=@('A','B','C' | ForEach-Object { $build.sides[$_].exe })
        if (@(Get-CimInstance Win32_Process -Filter "Name='darner.exe'" | Where-Object { $_.ExecutablePath -in $images }).Count) {
            throw 'A campaign executable is still running. Close its game normally before resuming.'
        }
    }
    $scriptHashes = [ordered]@{}
    foreach ($script in 'Measure-Darner.ps1','Compare-Darner.ps1','Read-DarnerMemoryLog.ps1','Read-DarnerGpuEngine.ps1') {
        $path=Join-Path $PSScriptRoot $script
        if (Test-Path -LiteralPath $path) { $scriptHashes[$script]=(Get-FileHash -LiteralPath $path).Hash }
    }
    $envInputs = @(Get-ChildItem Env: | Where-Object Name -like 'DARNER_*' | Sort-Object Name | ForEach-Object { [ordered]@{ name=$_.Name; value=$_.Value } })
    $config = [ordered]@{ profile=$Profile; scenarios=$Scenario; rounds=$Rounds; seconds=$Seconds; soakSeconds=$SoakSeconds; settings=$settings;
        seedHash=(Text-Hash (ConvertTo-Json -InputObject $inventory -Depth 4 -Compress)); gameHash=(Get-FileHash -LiteralPath $title.FullName).Hash;
        environmentHash=(Text-Hash (ConvertTo-Json -InputObject $envInputs -Depth 4 -Compress)); scripts=$scriptHashes; sides=$sides; hardware=$build.preflight }
    $fingerprint = Text-Hash (ConvertTo-Json -InputObject $config -Depth 10 -Compress)
    $planFile = Join-Path $root 'plan.json'
    $jobs = @()
    $orderings = 'ABC','BCA','CAB','CBA','BAC','ACB'
    $group = 0
    foreach ($mode in $Scenario) {
        for ($round=1; $round -le $Rounds; $round++) {
            $order = $orderings[$group % $orderings.Count]; $group++
            foreach ($c in $order.ToCharArray()) { $jobs += [ordered]@{ id=('{0}-{1:D2}-{2}' -f $mode,$round,$c); scenario=$mode; round=$round; side=[string]$c } }
        }
    }
    if (Test-Path -LiteralPath $planFile) {
        $old = Get-Content -Raw -LiteralPath $planFile | ConvertFrom-Json
        if ($old.fingerprint -cne $fingerprint) { throw 'Campaign identity changed (source, binary, save, game, tools, environment, hardware or settings). Start a new Out directory.' }
    } else { Json $planFile ([ordered]@{ fingerprint=$fingerprint; config=$config; jobs=$jobs }) }
    $added = 0
    foreach ($job in $jobs) {
        $dir = Join-Path $root "runs/$($job.id)"
        $null = New-Item -ItemType Directory -Force -Path $dir
        $prior = @(Get-ChildItem -LiteralPath $dir -Directory -Filter 'attempt-*' | Sort-Object Name)
        $finished = $false
        foreach ($attempt in $prior) {
            $receipt = Join-Path $attempt.FullName 'outcome.json'
            if (!(Test-Path -LiteralPath $receipt)) { Json $receipt @{status='interrupted'; files=@()}; continue }
            $r = Get-Content -Raw -LiteralPath $receipt | ConvertFrom-Json
            if ($r.status -eq 'ok') {
                if ((@($r.files.name | Sort-Object -Unique).Count -ne $r.files.Count) -or @('run.json','frames.csv','memory.csv','metrics.json' | Where-Object { $_ -notin $r.files.name }).Count) { throw "Incomplete capture receipt: $($job.id)" }
                foreach ($entry in $r.files) {
                    if ($entry.name -notin 'run.json','frames.csv','memory.csv','metrics.json','gpu-engines.csv' -or
                        (Get-FileHash -LiteralPath (Join-Path $attempt.FullName "measured/$($entry.name)")).Hash -cne $entry.sha256) { throw "Completed sample changed: $($job.id)" }
                }
                $finished = $true
            }
        }
        if ($finished -or ($prior.Count -and !$RetryFailed -and (Get-Content -Raw -LiteralPath (Join-Path $prior[-1].FullName 'outcome.json') | ConvertFrom-Json).status -eq 'failed') -or $added -ge $MaxNewRuns) { continue }
        $added++
        $attempt = Join-Path $dir ('attempt-{0:D4}' -f ($prior.Count + 1))
        $null = New-Item -ItemType Directory -Path $attempt
        $cache = Join-Path $attempt 'cache'
        $steps = if ($job.scenario -eq 'warm') { 'prime','warm' } else { $job.scenario }
        $length = if ($job.scenario -eq 'soak') { $SoakSeconds } else { $Seconds }
        $files = @(); $state = 'failed'; $stage = 'prepare'; $runDir = $null
        try {
            foreach ($stage in $steps) {
                $homeDir = Join-Path $attempt "$stage-state"
                $data = New-Item -ItemType Directory -Force -Path (Join-Path $homeDir 'data')
                Get-ChildItem -LiteralPath $seed.FullName -Force | ForEach-Object { Copy-Item -LiteralPath $_.FullName -Destination $data.FullName -Recurse -Force }
                $runDir = Join-Path $attempt $(if ($stage -eq 'prime') {'prime'} else {'measured'})
                Write-Host "$($job.id) / $stage / $length seconds. Follow the same scene route."
                $metrics = & "$PSScriptRoot/Measure-Darner.ps1" @settings -GameExe $title.FullName -Darner $build.sides[$job.side].exe -TestHome $homeDir -CacheDir $cache -Out $runDir -Scenario $stage -Seconds $length
            }
            $meta = Get-Content -Raw -LiteralPath (Join-Path $runDir 'run.json') | ConvertFrom-Json
            if (!$meta.completed -or $meta.build_sha256 -ne $sides[$job.side].sha256 -or $null -eq $metrics.n_intervals) { throw 'Incomplete capture or executable identity mismatch.' }
            Json (Join-Path $runDir 'metrics.json') $metrics
            foreach ($f in 'run.json','frames.csv','memory.csv','metrics.json','gpu-engines.csv') {
                $path = Join-Path $runDir $f
                if ($f -eq 'gpu-engines.csv' -and !(Test-Path -LiteralPath $path)) { continue }
                $files += [ordered]@{name=$f;sha256=(Get-FileHash -LiteralPath $path).Hash}
            }
            $state = 'ok'
        } catch {
            $_.Exception.Message | Set-Content -LiteralPath (Join-Path $attempt 'failure.txt') -Encoding UTF8
            Write-Warning "$($job.id) failed during $stage. See its local failure.txt."
        }
        Json (Join-Path $attempt 'outcome.json') ([ordered]@{status=$state;stage=$stage;files=$files})
    }
    $summary = & "$PSScriptRoot/Write-DarnerAbcReport.ps1" -Out $root
    if ($summary.failed -gt 0) { throw "$($summary.failed) scheduled samples failed. See report.html and attempts.csv." }
    if ($summary.rejectedComparisons -gt 0) { throw "$($summary.rejectedComparisons) comparisons rejected by capture validation. See comparison.csv." }
    Write-Host "$($summary.ok)/$($summary.planned) samples complete; $($summary.pending) pending. See report.html."
} finally { $lock.Dispose() }
