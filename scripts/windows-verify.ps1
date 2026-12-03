# Run one native verification gate on the checkout selected by windows.yml.
[CmdletBinding()]
param(
    [Parameter(Mandatory)]
    [ValidateSet('Source', 'Release', 'Policy', 'Core', 'Clippy', 'ClippyAll', 'Format', 'Workspace')]
    [string]$Stage
)
$ErrorActionPreference = 'Stop'
$target = 'x86_64-pc-windows-msvc'
$sourceDir = Join-Path $env:GITHUB_WORKSPACE 'source'
$evidenceDir = Join-Path $env:RUNNER_TEMP 'darner-evidence'
$env:CARGO_TARGET_DIR = Join-Path $env:RUNNER_TEMP 'darner-target'
$null = New-Item -ItemType Directory -Force -Path $evidenceDir
Set-Location -LiteralPath $sourceDir
$sha = git rev-parse --verify HEAD
if ($LASTEXITCODE -ne 0 -or $sha -cne $env:VERIFIED_SHA) { throw 'Wrong source checkout' }

$vswhere = "${env:ProgramFiles(x86)}\Microsoft Visual Studio\Installer\vswhere.exe"
$vs = & $vswhere -latest -products '*' -requires Microsoft.VisualStudio.Component.VC.Tools.x86.x64 -property installationPath
if (!$vs -or $LASTEXITCODE) { throw 'Visual Studio x64 C++ Build Tools required' }
& (Join-Path $vs 'Common7\Tools\Launch-VsDevShell.ps1') -Arch amd64 -HostArch amd64 -SkipAutomaticLocation
Set-Location -LiteralPath $sourceDir

$checks = [System.Collections.Generic.List[object]]::new()
$report = [ordered]@{ role = $env:VERIFY_ROLE; sha = $sha; stage = $Stage; checks = $checks }
$logPrefix = Join-Path $env:RUNNER_TEMP "darner-verify-$Stage"
function Invoke-Check {
    param([string]$Name, [string]$Program, [string[]]$Arguments, [int]$Minutes = 45, [switch]$ExactTest)
    # Fixed arguments; the Workspace stage quotes its runner config path for Start-Process.
    $stdout = "$logPrefix.$($checks.Count).stdout"
    $stderr = "$logPrefix.$($checks.Count).stderr"
    $timer = [Diagnostics.Stopwatch]::StartNew()
    $proc = Start-Process -FilePath $Program -ArgumentList $Arguments -WorkingDirectory $sourceDir `
        -NoNewWindow -PassThru -RedirectStandardOutput $stdout -RedirectStandardError $stderr
    try {
        if (!$proc.WaitForExit($Minutes * 60000)) {
            $proc.Kill($true)
            $state = 'timeout'
        } else {
            $state = if ($proc.ExitCode -eq 0) { 'passed' } else { 'failed' }
        }
        # The timed overload can return before redirected output has finished.
        $proc.WaitForExit()
        $exitCode = $proc.ExitCode
    } finally { $proc.Dispose() }
    $item = [ordered]@{ name = $Name; status = $state; exitCode = $exitCode; seconds = [math]::Round($timer.Elapsed.TotalSeconds, 2) }
    if ($ExactTest -and $state -eq 'passed' -and !(Select-String -LiteralPath $stdout -Pattern '^test result: ok\. 1 passed; 0 failed;' -Quiet)) {
        $item.status = 'missing-test'
    }
    if ($Stage -eq 'Release' -and $Name -eq 'version' -and $state -eq 'passed') {
        $version = Get-Content -LiteralPath $stdout -TotalCount 1
        if ($version -match '^darner [0-9A-Za-z.+-]+$') { $report.version = $version }
        else { $item.status = 'unexpected-version' }
    }
    if ($Stage -eq 'Format') {
        $item.formatDiffs = @(Select-String -LiteralPath $stdout -Pattern '^Diff in ').Count
        if ($exitCode -eq 1 -and $item.formatDiffs -gt 0) { $item.status = 'format-differences' }
    }
    if ($Stage -eq 'Workspace') {
        # Only publish Rust test identifiers and numeric summaries from libtest.
        $item.failedTests = @(Select-String -LiteralPath $stdout -Pattern '^test ([A-Za-z0-9_:]+) \.\.\. FAILED$' |
            ForEach-Object { $_.Matches[0].Groups[1].Value } | Sort-Object -Unique)
        $item.executables = @(Get-ChildItem -LiteralPath $env:DARNER_CI_TEST_OUTCOMES -Filter '*.json' -File |
            ForEach-Object { Get-Content -Raw -LiteralPath $_.FullName | ConvertFrom-Json } | Sort-Object binary)
        if ($state -eq 'passed' -and !$item.executables.Count) { $item.status = 'missing-runner-evidence' }
        $item.testGroups = @(Select-String -LiteralPath $stdout -Pattern '^test result: (ok|FAILED)\. (\d+) passed; (\d+) failed; (\d+) ignored;' |
            ForEach-Object { $g = $_.Matches[0].Groups; @{ passed = [int]$g[2].Value; failed = [int]$g[3].Value; ignored = [int]$g[4].Value } })
        $item.failedTargets = @(Select-String -LiteralPath $stderr -Pattern '^\s*`(-p [a-z0-9-]+ --(?:lib|(?:bin|test|doc) [a-z0-9_-]+))`$' |
            ForEach-Object { $_.Matches[0].Groups[1].Value } | Sort-Object -Unique)
    }
    $checks.Add($item)
    Write-Host "$Name $($item.status) (exit $exitCode)"
}
try {
    switch ($Stage) {
        Source {
            $report.repository = $env:GITHUB_REPOSITORY
            $report.driverSha = $env:GITHUB_SHA
            $report.runId = $env:GITHUB_RUN_ID
            $report.image = $env:ImageOS
            $report.imageVersion = $env:ImageVersion
            $report.os = [Environment]::OSVersion.Version.ToString()
            $report.target = $target
            $report.rustc = @(rustc -Vv)
            if ($LASTEXITCODE) { throw 'Pinned Rust toolchain unavailable' }
            $report.cargo = cargo -V
            if ($LASTEXITCODE) { throw 'Cargo unavailable' }
            $report.msvc = $env:VCToolsVersion
            $report.windowsSdk = $env:WindowsSDKVersion
            $report.lockSha256 = (Get-FileHash Cargo.lock).Hash
        }
        Release {
            Invoke-Check build cargo @('build', '--target', $target, '--release', '--locked', '-p', 'darner')
            if ($checks[0].status -eq 'passed') {
                $exe = Join-Path $env:CARGO_TARGET_DIR "$target\release\darner.exe"
                $report.sha256 = (Get-FileHash -LiteralPath $exe).Hash
                $report.bytes = (Get-Item -LiteralPath $exe).Length
                Invoke-Check version $exe @('--version')
                Invoke-Check help $exe @('--help')
            }
        }
        Policy { Invoke-Check policy cargo @('run', '--locked', '--quiet', '-p', 'xtask', '--', 'policy') }
        Core {
            $gpu = @('ahead::tests::ram_pressure_has_hysteresis', 'ahead::tests::only_idle_pool_is_trimmed',
                'residency::tests::texture_prefetch_follows_commit_with_hysteresis')
            $pipeline = @('cache::tests::version_bump_invalidates')
            if ($env:VERIFY_ROLE -ne 'baseline') {
                $gpu += @('ahead::tests::full_stores_release_only_unissued_buffers_when_commit_turns_critical',
                    'pool::tests::parked_pool_only_makes_ahead_the_empty_blocks_it_will_keep',
                    'memory::tests::replacement_structures_share_the_address_sweep_slot',
                    'residency::tests::regular_frame_reports_do_not_postpone_the_placement_line')
                $pipeline += 'cache::tests::hashing_separate_input_slices_keeps_the_contiguous_key'
            }
            foreach ($pkg in @('darner-gpu', 'darner-pipeline')) {
                $tests = if ($pkg -eq 'darner-gpu') { $gpu } else { $pipeline }
                foreach ($test in $tests) {
                    Invoke-Check $test cargo @('test', '--target', $target, '-p', $pkg, '--locked', '--lib', $test, '--', '--exact') -ExactTest
                }
            }
        }
        Clippy { Invoke-Check clippy cargo @('clippy','--target',$target,'--workspace','--all-targets','--locked','--','-D','warnings') }
        ClippyAll { Invoke-Check clippy-all cargo @('clippy','--target',$target,'--workspace','--all-targets','--all-features','--locked','--','-D','warnings') }
        Format { Invoke-Check fmt cargo @('fmt','--all','--','--check') }
        Workspace {
            $env:DARNER_CI_TEST_OUTCOMES = Join-Path $env:RUNNER_TEMP ("darner-test-{0}" -f [guid]::NewGuid())
            $null = New-Item -ItemType Directory -Path $env:DARNER_CI_TEST_OUTCOMES
            $cfg = Join-Path $env:RUNNER_TEMP 'darner-test-runner.toml'
            $runner = (Join-Path $PSScriptRoot 'windows-test-runner.ps1').Replace('\', '/')
            $runnerString = ConvertTo-Json -InputObject $runner -Compress
            @"
[target.x86_64-pc-windows-msvc]
runner = ["pwsh", "-NoLogo", "-NoProfile", "-NonInteractive", "-File", $runnerString]
"@ | Set-Content -Encoding utf8 -LiteralPath $cfg
            Invoke-Check workspace cargo @('--config', ('"' + $cfg + '"'), 'test', '--target', $target,
                '--workspace', '--locked', '--no-fail-fast') -Minutes 90
        }
    }
} finally {
    $report | ConvertTo-Json -Depth 5 | Set-Content -Encoding utf8 -LiteralPath (Join-Path $evidenceDir "$Stage.json")
}
if ($checks.status -contains 'format-differences') { Write-Warning 'Rustfmt differences recorded in Format.json' }
if (@($checks | Where-Object { $_.status -ne 'passed' }).Count) { throw "$Stage gate did not pass" }
