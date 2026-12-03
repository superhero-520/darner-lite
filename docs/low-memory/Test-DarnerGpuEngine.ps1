$ErrorActionPreference = 'Stop'
. "$PSScriptRoot/Read-DarnerGpuEngine.ps1"
function Counter([string]$id, $ticks, $use) {
    [pscustomobject]@{Name=$id; Timestamp_Sys100NS=$ticks; UtilizationPercentage=$use}
}
$n3d = 'pid_103_luid_0x00000000_0x00000304_phys_0_eng_0_engtype_3D'
$nCopy = 'pid_103_luid_0x00000000_0x00000304_phys_0_eng_1_engtype_Copy'
$nOther = 'pid_1030_luid_0x00000000_0x00000304_phys_0_eng_0_engtype_3D'
$nIgpu = 'pid_103_luid_0x00000000_0x00000305_phys_0_eng_0_engtype_3D'
$state = @{}
$base = [decimal]'176480487112134567'
$a = @(Read-DarnerGpuEngine 103 $state {
    Counter $n3d $base 100; Counter $nCopy $base 10; Counter $nIgpu $base 90; Counter $nOther $base 60
})
if ($a.Count -ne 3 -or @($a | Where-Object { $_.status -ne 'first_sample' -or $null -ne $_.util_pct }).Count) { throw 'Unprimed or wrong-process counters reported a rate.' }
$b = @(Read-DarnerGpuEngine 103 $state {
    Counter $n3d ($base + 100) 171; Counter $nCopy ($base + 100) 80; Counter $nIgpu ($base + 100) 90
})
if ($b[0].status -ne 'observed' -or $b[0].util_pct -ne '71' -or $b[1].util_pct -ne '70' -or $b[2].util_pct -ne '0' -or
    $b[2].adapter_luid -eq $b[0].adapter_luid -or $b[0].from_us -ne $a[0].unix_us) { throw 'Concurrent engines or adapters were conflated.' }
$c = @(Read-DarnerGpuEngine 103 $state { Counter $n3d ($base + 100) 171; Counter $nCopy ($base + 101) 0 })
if ($c.Count -ne 2 -or @($c | Where-Object status -eq 'invalid_delta').Count -ne 2 -or $state.ContainsKey($nIgpu)) { throw 'Stale instance or reset was accepted.' }
$d = @(Read-DarnerGpuEngine 103 $state { Counter $nIgpu ($base + 120) 91; Counter $n3d ($base + 101) 175; Counter $nCopy $null 1 })
if ($d[0].status -ne 'first_sample' -or $d[1].status -ne 'invalid_delta' -or $d[2].status -ne 'missing_counter') { throw 'Counter interruption treated as an observation.' }
$e = Read-DarnerGpuEngine 103 $state { throw 'Provider unavailable' }
if ($e.status -ne 'query_failed' -or $null -ne $e.util_pct -or $state.Count) { throw 'Provider failure became zero.' }
$f = Read-DarnerGpuEngine 103 $state { Counter $nOther $base 100 }
if ($f.status -ne 'no_engines' -or $null -ne $f.util_pct) { throw 'Absent process became zero.' }
Write-Host 'PASS WDDM process engine deltas, overlap, hybrid adapters, rollover, loss and unavailability'
