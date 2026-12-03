# Read only the timestamped host diagnostics needed for the benchmark, after sampling.
[CmdletBinding()]
param([Parameter(Mandatory)][string]$Log, [long]$FromUs, [long]$ToUs)
$ErrorActionPreference = 'Stop'
$summary = [ordered]@{ adapter=$null; dedicated_mib=$null; output_pixels=$null; resized=$false;
    oom_hresult_lines=$null; ahead_trim_lines=$null; ahead_trim_nominal_bytes=$null }
if (!(Test-Path -LiteralPath $Log -PathType Leaf)) { return [pscustomobject]$summary }
if ($FromUs -gt 0 -and $ToUs -gt $FromUs) {
    foreach ($key in 'oom_hresult_lines','ahead_trim_lines','ahead_trim_nominal_bytes') { $summary[$key] = 0L }
}
$pattern = "host device on the card the monitor is on|presenting to a window|the swap chain's buffers were made again for another size or format|0x8007000e|E_OUTOFMEMORY|idle buffers of 64 KiB made ahead released under critical commit pressure"
Select-String -LiteralPath $Log -Pattern $pattern | ForEach-Object {
    $line = $_.Line
    if ($line -notmatch '^(\S+Z)\s+(?:TRACE|DEBUG|INFO|WARN|ERROR)\b') { return }
    $stamp = [DateTimeOffset]::MinValue
    if (![DateTimeOffset]::TryParse($Matches[1], [Globalization.CultureInfo]::InvariantCulture, [Globalization.DateTimeStyles]::None, [ref]$stamp)) { return }
    $at = $stamp.ToUnixTimeMilliseconds() * 1000L
    if ($ToUs -gt 0 -and $at -ge $ToUs) { return }
    if ($line -match 'host device on the card the monitor is on.*?\badapter=(.+?)\s+own_memory_mb=(\d+)') {
        $summary.adapter = $Matches[1]; $summary.dedicated_mib = [long]$Matches[2]
    } elseif ($line -match "(?:presenting to a window|the swap chain's buffers were made again for another size or format).*?\bwidth=(\d+)\s+height=(\d+)") {
        $size = "$($Matches[1])x$($Matches[2])"
        if ($at -ge $FromUs -and $summary.output_pixels -and $summary.output_pixels -ne $size) { $summary.resized = $true }
        $summary.output_pixels = $size
    }
    if ($null -eq $summary.oom_hresult_lines -or $at -lt $FromUs) { return }
    if ($line -match '\s(?:ERROR|WARN)\s' -and $line -match '\b(?:0x8007000e|E_OUTOFMEMORY)\b') { $summary.oom_hresult_lines++ }
    if ($line -match 'idle buffers of 64 KiB made ahead released under critical commit pressure.*?\bshared=(\d+)\s+card=(\d+)') {
        $summary.ahead_trim_lines++
        $summary.ahead_trim_nominal_bytes += 65536L * ([long]$Matches[1] + [long]$Matches[2])
    }
}
[pscustomobject]$summary
