# WDDM engine instances are keyed by PID, adapter LUID, physical adapter and
# engine. A 3D engine and a copy engine can run at the same time.
function Read-DarnerGpuEngine {
    param([int]$ProcessId, [hashtable]$Previous, [scriptblock]$Query = {
        param($Id)
        Get-CimInstance -ClassName Win32_PerfRawData_GPUPerformanceCounters_GPUEngine -Filter "Name LIKE 'pid_${Id}_%'" -Property Name,UtilizationPercentage,Timestamp_Sys100NS -OperationTimeoutSec 2 -ErrorAction Stop
    })

    $status = 'no_engines'
    try { $instances = @(& $Query $ProcessId) }
    catch { $instances = @(); $status = 'query_failed' }
    $now = [DateTimeOffset]::UtcNow.ToUnixTimeMilliseconds() * 1000L
    $next = @{}
    $rows = 0
    foreach ($item in $instances) {
        $name = [string]$item.Name
        if ($name -notmatch '^pid_(\d+)_luid_(0x[0-9a-f]+_0x[0-9a-f]+)_phys_(\d+)_eng_(\d+)_engtype_(.+)$') { continue }
        if ([long]$Matches[1] -ne $ProcessId) { continue }
        $row = [ordered]@{from_us=$null; unix_us=$now; process_id=$ProcessId; adapter_luid=$Matches[2];
            physical=[int]$Matches[3]; engine=[int]$Matches[4]; engine_type=$Matches[5]; util_pct=$null; status='first_sample'}
        # The raw UtilizationPercentage is a PERF_100NSEC_TIMER. Both
        # differences are in 100 ns units. Decimal preserves each tick
        # before subtraction for large UInt64 values.
        if ($null -eq $item.Timestamp_Sys100NS -or $null -eq $item.UtilizationPercentage) {
            $row.status = 'missing_counter'
        } else {
            $tick = [decimal]$item.Timestamp_Sys100NS
            $busy = [decimal]$item.UtilizationPercentage
            $prior = $Previous[$name]
            if ($null -ne $prior) {
                $elapsed = $tick - $prior.tick
                $work = $busy - $prior.busy
                $row.from_us = $prior.us
                if ($elapsed -gt 0 -and $work -ge 0 -and $work -le $elapsed) {
                    $row.util_pct = ([double](100 * $work / $elapsed)).ToString('R', [Globalization.CultureInfo]::InvariantCulture)
                    $row.status = 'observed'
                } else { $row.status = 'invalid_delta' }
            }
            $next[$name] = @{tick=$tick; busy=$busy; us=$now}
        }
        [pscustomobject]$row
        $rows++
    }
    $Previous.Clear()
    foreach ($name in $next.Keys) { $Previous[$name] = $next[$name] }
    if (!$rows) {
        [pscustomobject]@{from_us=$null; unix_us=$now; process_id=$ProcessId; adapter_luid=$null;
            physical=$null; engine=$null; engine_type=$null; util_pct=$null; status=$status}
    }
}
