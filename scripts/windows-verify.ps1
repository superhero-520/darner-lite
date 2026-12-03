# Run one native verification gate on the checkout selected by windows.yml.
[CmdletBinding()]
param(
    [Parameter(Mandatory)]
    [ValidateSet('Source', 'Release', 'Policy', 'Core', 'Clippy', 'ClippyAll', 'Format', 'Workspace', 'ReviewCore', 'Bench')]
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
if ($env:VERIFY_ROLE -eq 'phase2') {
    $tree = git write-tree
    if ($LASTEXITCODE -or $tree -cne $env:REVIEW_TREE) { throw 'Unexpected phase two source tree' }
    git diff --quiet
    if ($LASTEXITCODE) { throw 'Unstaged changes in the reviewed source checkout' }
    $report.reviewSha = $env:REVIEW_SHA
    $report.tree = $tree
    $report.driverSha = $env:GITHUB_SHA
}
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
        . (Join-Path $PSScriptRoot 'windows-test-runner.ps1')
        $named = Get-NamedTestOutcomes $stdout
        foreach ($key in $named.Keys) { $item[$key] = $named[$key] }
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
            $byPackage = [ordered]@{'darner-gpu'=$gpu; 'darner-pipeline'=$pipeline}
            if ($env:VERIFY_ROLE -eq 'current') {
                $byPackage['darner-gpu'] += @(
                    'ahead::tests::shared_reserve_tracks_physical_and_nonlocal_pressure_independently',
                    'ahead::tests::shared_reserve_accounts_for_growth_between_samples',
                    'ahead::tests::shared_reserve_reclaims_in_batches_without_touching_issued_buffers',
                    'pool::tests::inflight_spare_rechecks_the_pool_before_retention',
                    'pool::tests::an_empty_block_returned_during_speculation_satisfies_the_spare_limit',
                    'host::spare::concurrent_scratch_returns_share_one_byte_limit',
                    'host::spare::upload_oom_reclaims_shared_scratch_before_one_retry',
                    'shadow::exact_tests::bounded_exact_eviction_preserves_held_and_recent_views',
                    'shadow::exact_tests::pressure_retires_idle_exact_views_without_another_miss',
                    'residency::tests::disabled_title_and_window_copies_have_distinct_placement_counters',
                    'ahead::tests::a_full_card_store_needs_no_refill_budget_query',
                    'pool::tests::parked_block_reservations_share_the_nonlocal_ceiling_between_samples',
                    'resource::park::tests::each_move_uses_the_budget_from_its_own_sample',
                    'host::tests::list_close_reports_the_returned_hresult_without_guessing_the_cause',
                    'bench::tests::byte_deltas_round_trip_at_sub_page_sizes_and_across_a_megabyte',
                    'cardmeter::tests::the_two_names_are_shortened_independently_at_character_boundaries'
                )
                $byPackage['darner-formats'] = @('bcpack::goldens::independent_synthetic_goldens')
                $byPackage['darner-hle'] = @('modules::dstorage::tests::bcpack_requests_unpack_into_the_destination',
                    'modules::dstorage::tests::zlib_then_bcpack')
            }
            foreach ($pkg in $byPackage.Keys) {
                $tests = $byPackage[$pkg]
                foreach ($test in $tests) {
                    Invoke-Check $test cargo @('test', '--target', $target, '-p', $pkg, '--locked', '--lib', $test, '--', '--exact') -ExactTest
                }
            }
        }
        ReviewCore {
            foreach ($test in @(
                'host::planned_budget_tests::a_small_budget_change_cannot_release_the_whole_reserve',
                'resource::park::tests::each_move_uses_the_budget_from_its_own_sample',
                'host::spare::prelude_close_oom_replays_once_on_a_fresh_pair',
                'host::tests::list_close_reports_the_returned_hresult_without_guessing_the_cause'
            )) {
                Invoke-Check $test cargo @('test', '--target', $target, '--locked', '-p', 'darner-gpu', '--lib', $test, '--', '--exact') -ExactTest
            }
        }
        Bench {
            $benchDir = Join-Path $PSScriptRoot '../docs/low-memory'
            foreach ($shell in @('pwsh', 'powershell')) {
                $version = & $shell -NoProfile -NonInteractive -Command '$PSVersionTable.PSVersion.ToString()'
                if ($LASTEXITCODE -or ($shell -eq 'pwsh' -and $version -notmatch '^7\.') -or
                    ($shell -eq 'powershell' -and $version -notmatch '^5\.1\.')) { throw "Unexpected $shell version" }
                $report[$shell] = $version
                foreach ($script in @('Test-Analysis.ps1', 'Test-DarnerPair.ps1')) {
                    $file = Join-Path $benchDir $script
                    Invoke-Check "$shell/$script" $shell @('-NoLogo', '-NoProfile', '-NonInteractive', '-File', ('"' + $file + '"'))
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
