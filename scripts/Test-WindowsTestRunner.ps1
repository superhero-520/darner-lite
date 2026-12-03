# PowerShell 7 fixture. No game, source checkout or GPU required.
$ErrorActionPreference = 'Stop'
. (Join-Path $PSScriptRoot 'windows-test-runner.ps1')

$shader = 'darner_shader-233dcc1b167c374f.exe'
if ((Get-TestLimitSeconds (Join-Path 'target' $shader)) -ne 2700) { throw 'Wrong shader library limit' }
foreach ($ordinary in @(
    'darner_gpu-233dcc1b167c374f.exe', 'darner_shader_tests-233dcc1b167c374f.exe',
    'prefix_darner_shader-233dcc1b167c374f.exe', 'darner_shader-233dcc1b167c374f.exe.old',
    'darner_shader-233dcc1b167c374.exe', 'darner_shader-233dcc1b167c374x.exe',
    'darner_shader-233dcc1b167c374f.dll', (Join-Path $shader 'xtask.exe')
)) {
    if ((Get-TestLimitSeconds $ordinary) -ne 600) { throw "Unexpected extended limit for $ordinary" }
}

$previous = $env:DARNER_CI_TEST_OUTCOMES
$dir = Join-Path ([IO.Path]::GetTempPath()) ([guid]::NewGuid().ToString())
$null = New-Item -ItemType Directory -Path $dir
$env:DARNER_CI_TEST_OUTCOMES = $dir
$pwsh = (Get-Process -Id $PID).Path
try {
    $sample = Join-Path $dir 'libtest.stdout'
    @('test emit::b ... ok', 'test emit::A ... ok', 'test emit::b ... ok', 'test emit::A ... FAILED',
      'test emit::no_device ... ignored, arbitrary reason', 'test emit::manual ... ignored',
      'test invalid/path ... ok', 'test emit::partial ...', 'test emit::extra ... ok, non-libtest text') |
        Set-Content -LiteralPath $sample
    $names = Get-NamedTestOutcomes $sample
    if (($names.passedTests -join ',') -cne 'emit::A,emit::b' -or ($names.failedTests -join ',') -cne 'emit::A' -or
        ($names.ignoredTests -join ',') -cne 'emit::manual,emit::no_device') { throw 'Incorrect named libtest outcomes' }

    $timeout = Invoke-TestCommand @($pwsh, '-NoProfile', '-Command', 'Start-Sleep -Seconds 30') 1
    $failure = Invoke-TestCommand @($pwsh, '-NoProfile', '-Command', 'exit 7') 20
    $success = Invoke-TestCommand @($pwsh, '-NoProfile', '-Command', 'exit 0') 20
    if ($timeout -ne 124 -or $failure -ne 7 -or $success -ne 0) { throw 'Incorrect child exit code' }
    $records = @(Get-ChildItem -LiteralPath $dir -File -Filter '*.json' | ForEach-Object {
        Get-Content -Raw -LiteralPath $_.FullName | ConvertFrom-Json
    })
    if ($records.Count -ne 3 -or
        @($records | Where-Object { $_.status -eq 'timeout' -and $_.exitCode -eq 124 -and $_.limitSeconds -eq 1 }).Count -ne 1 -or
        @($records | Where-Object { $_.status -eq 'failed' -and $_.exitCode -eq 7 }).Count -ne 1 -or
        @($records | Where-Object { $_.status -eq 'passed' -and $_.exitCode -eq 0 }).Count -ne 1) {
        throw 'Incorrect test outcome records'
    }
} finally {
    $env:DARNER_CI_TEST_OUTCOMES = $previous
    Remove-Item -LiteralPath $dir -Force -Recurse
}
