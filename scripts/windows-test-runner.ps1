# Cargo target runner. Leave the test's streams attached to Cargo so it can
# continue with --no-fail-fast and retain the original diagnostics.
$ErrorActionPreference = 'Stop'

function Get-TestLimitSeconds([string]$Program) {
    # On the hosted runner the shader libtest finishes its oracle after the
    # ordinary ten-minute limit. Extend only Cargo's hashed shader library PE.
    if ([IO.Path]::GetFileName($Program) -cmatch '\Adarner_shader-[0-9a-f]{16}\.exe\z') { return 2700 }
    return 600
}

function Invoke-TestCommand([string[]]$Command, [int]$LimitSeconds) {
    $start = [Diagnostics.ProcessStartInfo]::new()
    $start.FileName = $Command[0]
    $start.UseShellExecute = $false
    for ($i = 1; $i -lt $Command.Count; $i++) { $start.ArgumentList.Add($Command[$i]) }
    $watch = [Diagnostics.Stopwatch]::StartNew()
    $proc = [Diagnostics.Process]::Start($start)
    try {
        if (!$proc.WaitForExit($LimitSeconds * 1000)) {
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
        limitSeconds = $LimitSeconds; seconds = [math]::Round($watch.Elapsed.TotalSeconds, 2)
    }
    $file = Join-Path $env:DARNER_CI_TEST_OUTCOMES ("{0}.json" -f [guid]::NewGuid())
    $record | ConvertTo-Json | Set-Content -Encoding utf8 -LiteralPath $file
    return $exitCode
}

if ($MyInvocation.InvocationName -ne '.') {
    if (!$args.Count) { throw 'Expected the test executable' }
    exit (Invoke-TestCommand $args (Get-TestLimitSeconds $args[0]))
}
