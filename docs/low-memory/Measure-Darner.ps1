# Windows PowerShell 5.1 / PowerShell 7. Start after reaching the same checkpoint each run.
[CmdletBinding()]
param(
    [Parameter(Mandatory)][string]$Darner,
    [Parameter(Mandatory)][string]$GameExe,
    [Parameter(Mandatory)][string]$Out,
    [Parameter(Mandatory)][string]$Scene,
    [Parameter(Mandatory)][ValidateSet('series-s','series-x')][string]$Console,
    [Parameter(Mandatory)][ValidateSet('off','dlaa','quality','balanced','performance','ultraperformance')][string]$Dlss,
    [ValidateSet('1440','1080to1440','4k')][string]$SeriesXResolution = '1440',
    [ValidateSet('default','hardware','software','off')][string]$RayTracing = 'default',
    [ValidateSet('full','high','medium','half','low')][string]$TextureQuality = 'full',
    [ValidateRange(1,1000)][int]$FpsCap = 1000,
    [ValidatePattern('^[1-9]\d*x[1-9]\d*$')][string]$ObservedOutput,
    [ValidateRange(10,86400)][int]$Seconds = 180,
    [ValidateRange(5,3600)][int]$Warmup = 30,
    [ValidateSet(0,4096,6144,8192)][int]$BudgetMiB = 0,
    [ValidateSet('single','cold','warm','transition','soak','prime')][string]$Scenario = 'single',
    [string]$CacheDir,
    [string]$ExpectedGpu,
    [ValidateSet(0,4,6,8)][int]$ExpectedVramGiB = 0,
    [ValidateRange(0,1024)][int]$ExpectedRamGiB = 0,
    [string]$TestHome = "$env:LOCALAPPDATA\Darner-R9000P-ab"
)
$ErrorActionPreference = 'Stop'
if ($env:OS -ne 'Windows_NT') { throw 'Capture requires Windows.' }
$bin = (Get-Item -LiteralPath $Darner).FullName
$title = (Get-Item -LiteralPath $GameExe).FullName
$dir = $ExecutionContext.SessionState.Path.GetUnresolvedProviderPathFromPSPath($Out)
$TestHome = $ExecutionContext.SessionState.Path.GetUnresolvedProviderPathFromPSPath($TestHome)
if (Test-Path -LiteralPath $dir) { throw "Choose a new run folder: $dir" }
if (!$CacheDir) { $CacheDir = Join-Path $TestHome 'cache' }
$CacheDir = $ExecutionContext.SessionState.Path.GetUnresolvedProviderPathFromPSPath($CacheDir)
foreach ($path in $dir, $TestHome, $CacheDir) {
    for ($p = [IO.DirectoryInfo]$path; $null -ne $p; $p = $p.Parent) {
        $gitDir = Join-Path $p.FullName '.git'
        if ((Test-Path -LiteralPath $gitDir -PathType Leaf) -or (Test-Path -LiteralPath (Join-Path $gitDir 'HEAD'))) {
            throw "Use a folder outside a checkout: $path"
        }
    }
}
$null = New-Item -ItemType Directory -Path $dir
$csv = Join-Path $dir 'frames.csv'
# No extra ETW provider or PowerShell per-frame polling. This independent 2 s sampler
# continues recording process memory and system commit through a render stall.
if (-not ('DarnerPerfInfo' -as [type])) {
    Add-Type -TypeDefinition @'
using System;
using System.ComponentModel;
using System.Runtime.InteropServices;
public static class DarnerPerfInfo {
    [StructLayout(LayoutKind.Sequential)] struct Info {
        public uint cb;
        public UIntPtr CommitTotal, CommitLimit, CommitPeak, PhysicalTotal, PhysicalAvailable,
            SystemCache, KernelTotal, KernelPaged, KernelNonpaged, PageSize;
        public uint HandleCount, ProcessCount, ThreadCount;
    }
    [DllImport("psapi.dll", SetLastError = true)]
    static extern bool GetPerformanceInfo(out Info p, uint cb);
    public static ulong[] CommitBytes() {
        Info p;
        if (!GetPerformanceInfo(out p, (uint)Marshal.SizeOf(typeof(Info))))
            throw new Win32Exception(Marshal.GetLastWin32Error());
        ulong page = p.PageSize.ToUInt64();
        return new ulong[] { p.CommitTotal.ToUInt64() * page, p.CommitLimit.ToUInt64() * page };
    }
}
'@
}
$start = New-Object Diagnostics.ProcessStartInfo
$start.FileName = $bin
$start.WorkingDirectory = Split-Path -LiteralPath $bin
$start.UseShellExecute = $false
# Only the test save and cache are shared across runs. Each launch has clean F1 settings.
$sessionHome = Join-Path $TestHome ('sessions\' + [guid]::NewGuid().ToString('N'))
$start.EnvironmentVariables['DARNER_HOME'] = $sessionHome
$start.EnvironmentVariables['DARNER_DATA_DIR'] = Join-Path $TestHome 'data'
$start.EnvironmentVariables['DARNER_CACHE_DIR'] = $CacheDir
foreach ($name in 'DARNER_HOME_PICKED','DARNER_CACHE_DIR_PICKED','DARNER_PRELOAD','DARNER_CLEAR_SHADERS') {
    $start.EnvironmentVariables.Remove($name)
}
$start.EnvironmentVariables['DARNER_UPDATE_CHECK'] = '0'
# windows file names cannot contain a double quote. The two quoted arguments end in file names.
$start.Arguments = 'play "{0}" --dlss {1} --fps {2} --no-framegen-ready --set "DARNER_BENCH_CSV={3}" --set DARNER_MFG_UNLOCKER=0 --set DARNER_PRESENT_QUEUE=0 --set DARNER_PRESENT_ASIDE=0 --set DARNER_TEXTURE_QUALITY={4}' -f $title, $Dlss, $FpsCap, $csv, $TextureQuality
if ($Console -eq 'series-s') { $start.Arguments += ' --series-s' } else { $start.Arguments += " --res $SeriesXResolution" }
switch ($RayTracing) {
    'hardware' { $start.Arguments += ' --set DARNER_HW_RT=1 --set DARNER_BVH_BUILDER=0' }
    'software' { $start.Arguments += ' --set DARNER_HW_RT=0 --set DARNER_BVH_BUILDER=1' }
    'off' { $start.Arguments += ' --set DARNER_HW_RT=0 --set DARNER_BVH_BUILDER=0' }
}
if ($BudgetMiB) { $start.Arguments += " --set DARNER_VRAM_BUDGET_MB=$BudgetMiB" }
$gpus = @()
try { $gpus = @(Get-CimInstance Win32_VideoController -ErrorAction Stop | Sort-Object DeviceID | ForEach-Object { "$($_.Name) $($_.DriverVersion)" }) } catch { Write-Warning 'Windows driver inventory unavailable.' }
# AdapterRAM from Win32_VideoController is a 32-bit value. Use the selected host
# adapter's DXGI DedicatedVideoMemory from the Darner log, including on hybrid laptops.
$ramBytes = $null
$system = $null
try { $system = Get-CimInstance Win32_ComputerSystem -ErrorAction Stop; $ramBytes = $system.TotalPhysicalMemory } catch { Write-Warning 'Windows physical memory inventory unavailable.' }
$installedBytes = $null
try {
    $modules = @(Get-CimInstance Win32_PhysicalMemory -ErrorAction Stop)
    if ($modules.Count -and !($modules | Where-Object { !$_.Capacity })) { $installedBytes = ($modules | Measure-Object Capacity -Sum).Sum }
} catch { Write-Warning 'Installed DIMM capacities unavailable.' }
$ramClassBytes = if ($installedBytes) { $installedBytes } else { $ramBytes }
$meta = [ordered]@{ scene=$Scene; scenario=$Scenario; seconds=$Seconds; warmup=$Warmup; cap_mib=$BudgetMiB; console=$Console;
    resolution=$(if ($Console -eq 'series-x') { $SeriesXResolution } else { 'series-s' }); rt=$RayTracing; texture=$TextureQuality;
    fps_cap=$FpsCap; output_pixels=$null; effective=$null; dlss=$Dlss; framegen='off'; gpu_drivers=$gpus; adapter=$null; dedicated_mib=$null; ram_bytes=$ramBytes; installed_ram_bytes=$installedBytes; model=$system.Model; log_signals=$null; first_host_present_ms=$null; os=[Environment]::OSVersion.VersionString;
    build_sha256=(Get-FileHash -LiteralPath $bin -Algorithm SHA256).Hash; start_us=$null; end_us=$null; completed=$false }
$metadata = Join-Path $dir 'run.json'
$meta | ConvertTo-Json | Set-Content -LiteralPath $metadata -Encoding UTF8
if ($ExpectedRamGiB -and (!$ramClassBytes -or [Math]::Abs($ramClassBytes / 1GB - $ExpectedRamGiB) -gt 1)) {
    throw "Requested $ExpectedRamGiB GiB RAM (1 GiB tolerance); Windows reported $ramClassBytes bytes. See run.json."
}
$log = @()
$launchUs = [DateTimeOffset]::UtcNow.ToUnixTimeMilliseconds() * 1000L
$proc = [Diagnostics.Process]::Start($start)
try {
    Write-Host "Darner log folder: $sessionHome\logs"
    while (!(Test-Path -LiteralPath $csv)) {
        if ($proc.WaitForExit(500)) { throw "Darner exited before recording frames (code $($proc.ExitCode))." }
    }
    $log = @(Get-ChildItem -LiteralPath (Join-Path $sessionHome 'logs') -Filter "*-$($proc.Id).log")
    if ($log.Count -ne 1) { throw 'Cannot identify Darner startup log for the measured PID.' }
    $header = Get-Content -TotalCount 1 -LiteralPath $log[0].FullName
    $keys = 'DARNER_(?:DLSS(?:_MODE)?|NATIVE_1440P|RENDER_1080P|MENU_(?:CONSOLE|S_RES|RES|FRAMEGEN|FPS)|FRAMEGEN(?:_X)?|FSR_FRAMEGEN|PRESENT_(?:QUEUE|ASIDE)|HW_RT|BVH_BUILDER|TEXTURE_QUALITY)'
    $settings = @([regex]::Matches($header, "(?:^|\s)($keys)=([^\s]+)") | ForEach-Object { $_.Value.Trim() } | Sort-Object -Unique)
    if ($settings -notcontains "DARNER_MENU_CONSOLE=$Console" -or $settings -notcontains 'DARNER_MENU_FRAMEGEN=0' -or
        $settings -notcontains 'DARNER_PRESENT_QUEUE=0' -or $settings -notcontains 'DARNER_PRESENT_ASIDE=0' -or
        ($settings -match '^DARNER_(?:FRAMEGEN(?:_X)?|FSR_FRAMEGEN)=[1-9]')) { throw 'Unexpected effective console, Present path or frame generation in Darner log.' }
    if (($Dlss -ne 'off') -ne ($settings -contains 'DARNER_DLSS=1')) { throw 'Effective DLSS availability differs from request. Check the Darner log.' }
    $meta.effective = $settings
    Write-Host "Scenario: $Scenario. Scene or repeatable route: $Scene"
    $null = Read-Host 'Reach the checkpoint, then press Enter here and return focus to the game during warm-up'
    if ($proc.WaitForExit(1000 * $Warmup)) { throw "Darner exited before sampling (code $($proc.ExitCode))." }
    if (!(Test-Path -LiteralPath $csv)) { throw 'No frame CSV. Check that the renderer started and the build supports DARNER_BENCH_CSV.' }
    if ($ExpectedGpu -or $ExpectedVramGiB) {
        $initial = & "$PSScriptRoot/Read-DarnerMemoryLog.ps1" -Log $log[0].FullName
        if ($ExpectedGpu -and (!$initial.adapter -or $initial.adapter.IndexOf($ExpectedGpu, [StringComparison]::OrdinalIgnoreCase) -lt 0)) {
            throw "Expected GPU containing '$ExpectedGpu'; Darner reported '$($initial.adapter)'."
        }
        if ($ExpectedVramGiB -and ($null -eq $initial.dedicated_mib -or [Math]::Abs($initial.dedicated_mib - 1024 * $ExpectedVramGiB) -gt 256)) {
            throw 'Selected adapter does not match the requested dedicated VRAM class (256 MiB tolerance), or DXGI hardware identity is unavailable.'
        }
    }
    $watch = [Diagnostics.Stopwatch]::StartNew()
    $meta.start_us = [DateTimeOffset]::UtcNow.ToUnixTimeMilliseconds() * 1000L
    $meta.end_us = $meta.start_us + [long]$Seconds * 1000000L
    $meta | ConvertTo-Json | Set-Content -LiteralPath $metadata -Encoding UTF8
    . "$PSScriptRoot/Read-DarnerGpuEngine.ps1"
    $sampleFile = Join-Path $dir 'memory.csv'
    $engineFile = Join-Path $dir 'gpu-engines.csv'
    $enginePrevious = @{}
    $writer = New-Object IO.StreamWriter($sampleFile, $false)
    try {
        $writer.WriteLine('elapsed_ms,working_set_bytes,private_bytes,system_commit_bytes,system_commit_limit_bytes,process_cpu_ticks')
        while ($watch.ElapsedMilliseconds -lt $Seconds * 1000) {
            $proc.Refresh()
            $commit = [DarnerPerfInfo]::CommitBytes()
            $writer.WriteLine((@($watch.ElapsedMilliseconds,$proc.WorkingSet64,$proc.PrivateMemorySize64,$commit[0],$commit[1],$proc.TotalProcessorTime.Ticks) -join ','))
            $writer.Flush()
            Read-DarnerGpuEngine -ProcessId $proc.Id -Previous $enginePrevious |
                Export-Csv -NoTypeInformation -LiteralPath $engineFile -Append
            $wait = [int][Math]::Min(2000, [Math]::Max(0, $Seconds * 1000 - $watch.ElapsedMilliseconds))
            if ($proc.WaitForExit($wait)) { throw "Darner exited during the measurement (code $($proc.ExitCode))." }
        }
    } finally { $writer.Dispose() }
    Write-Host 'Measurement window finished. Play for a few more frames, then quit normally to finish the CSV.'
    $proc.WaitForExit()
    $signals = & "$PSScriptRoot/Read-DarnerMemoryLog.ps1" $log[0].FullName $meta.start_us $meta.end_us
    $meta.log_signals = $signals
    $meta.adapter = $signals.adapter
    $meta.dedicated_mib = $signals.dedicated_mib
    if ($signals.resized) { throw 'Swap chain size changed during the measurement.' }
    $size = $signals.output_pixels
    $first = Import-Csv -LiteralPath $csv | Select-Object -First 1
    if ($first -and [long]$first.unix_us -ge $launchUs) { $meta.first_host_present_ms = ([long]$first.unix_us - $launchUs) / 1000.0 }
    if ($size -and $ObservedOutput -and $size -ne $ObservedOutput) { throw "Swap chain $size differs from the operator's $ObservedOutput." }
    $meta.output_pixels = if ($size) { $size } else { $ObservedOutput }
    $meta['output_source'] = if ($size) { 'swap_chain_log' } else { 'operator' }
    if (!$meta.output_pixels) { throw 'No swap chain dimensions in the log. Repeat with -ObservedOutput WIDTHxHEIGHT after verifying the actual picture size.' }
    $meta['exit_code'] = $proc.ExitCode
    $meta.completed = $proc.ExitCode -eq 0
    $meta | ConvertTo-Json | Set-Content -LiteralPath $metadata -Encoding UTF8
    if (!$meta.completed) { throw "Darner exited with code $($proc.ExitCode). Partial artifacts are in $dir." }
} catch {
    # Keep failed runs alongside successful ones. Never start a paired run while
    # this process is still using the adapter or writing into its private save directory.
    if ($Scenario -ne 'single' -and !$proc.HasExited) {
        Write-Warning "Capture stopped: $($_.Exception.Message) Quit this Darner instance normally to finish recording the failed run."
        $proc.WaitForExit()
    }
    throw
} finally {
    try {
        if (!$meta.completed) {
            if ($proc.HasExited) { $meta['exit_code'] = $proc.ExitCode }
            if ($log.Count -eq 1) {
                $signals = & "$PSScriptRoot/Read-DarnerMemoryLog.ps1" $log[0].FullName $meta.start_us $meta.end_us
                $meta.log_signals = $signals; $meta.adapter = $signals.adapter; $meta.dedicated_mib = $signals.dedicated_mib
            }
            $meta | ConvertTo-Json | Set-Content -LiteralPath $metadata -Encoding UTF8
        }
    } finally { $proc.Dispose() }
}
& "$PSScriptRoot/Compare-Darner.ps1" -Baseline $dir
