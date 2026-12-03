# Cargo target runner. Forward arguments directly to the test PE and leave its
# streams attached to Cargo, which can then continue with --no-fail-fast.
$ErrorActionPreference = 'Stop'
if (!$args.Count) { throw 'Expected the test executable' }
$start = [Diagnostics.ProcessStartInfo]::new()
$start.FileName = $args[0]
$start.UseShellExecute = $false
for ($i = 1; $i -lt $args.Count; $i++) { $start.ArgumentList.Add($args[$i]) }
$limit = 600
$watch = [Diagnostics.Stopwatch]::StartNew()
$proc = [Diagnostics.Process]::Start($start)
try {
    if (!$proc.WaitForExit($limit * 1000)) {
        $proc.Kill($true)
        $proc.WaitForExit()
        $state = 'timeout'
        $exitCode = 124
    } else {
        $exitCode = $proc.ExitCode
        $state = if ($exitCode -eq 0) { 'passed' } else { 'failed' }
    }
} finally { $proc.Dispose() }
$record = @{
    binary = [IO.Path]::GetFileName($start.FileName); status = $state; exitCode = $exitCode
    limitSeconds = $limit; seconds = [math]::Round($watch.Elapsed.TotalSeconds, 2)
}
$file = Join-Path $env:DARNER_CI_TEST_OUTCOMES ("{0}.json" -f [guid]::NewGuid())
$record | ConvertTo-Json | Set-Content -Encoding utf8 -LiteralPath $file
exit $exitCode
