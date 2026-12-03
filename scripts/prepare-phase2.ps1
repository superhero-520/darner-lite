# Reconstruct the reviewed engine changes in a disposable checkout.
$ErrorActionPreference = 'Stop'
$driver = Join-Path $env:GITHUB_WORKSPACE 'driver'
$review = Join-Path $driver 'docs/low-memory/archive/phase2/patches'
$driverSha = git -C $driver rev-parse --verify HEAD
if ($LASTEXITCODE -or $driverSha -cne $env:REVIEW_SHA -or $driverSha -cne $env:GITHUB_SHA) {
    throw 'Unexpected revision of the archived review patches'
}
$source = Join-Path $env:GITHUB_WORKSPACE 'source'
$evidence = Join-Path $env:RUNNER_TEMP 'darner-evidence'
$null = New-Item -ItemType Directory -Force -Path $evidence
$base = git -C $source rev-parse --verify HEAD
if ($LASTEXITCODE -or $base -cne $env:VERIFIED_SHA) { throw 'Wrong source checkout' }
$names = @('01-adaptive-reserve.patch', '02-parked-budget.patch', '03-prelude-retry.patch', '04-close-hresult.patch')
$patches = foreach ($name in $names) {
    $path = Join-Path $review "$name.txt"
    $before = git -C $source write-tree
    if ($LASTEXITCODE) { throw 'Could not identify the current source tree' }
    # The review files also carry explanatory docs. Select the engine source
    # paths explicitly so no other change from the review tree is executed.
    git -C $source apply --index --whitespace=nowarn --include=crates/darner-gpu/src/host.rs `
        --include=crates/darner-gpu/src/pool.rs --include=crates/darner-gpu/src/resource/park.rs -- $path
    if ($LASTEXITCODE) { throw "Could not apply $name to the fixed base" }
    $tree = git -C $source write-tree
    if ($LASTEXITCODE -or $tree -ceq $before) { throw "No source change from $name" }
    [ordered]@{ name = $name; sha256 = (Get-FileHash -LiteralPath $path).Hash; tree = $tree }
}
# The earlier native review recorded this tree after applying the four
# source-only deltas to VERIFIED_SHA. Keep that exact engine content.
if ($tree -cne 'b375e8de0287b93d6ca0892fdf5d79dc3eba3730') { throw 'Unexpected final reviewed source tree' }
$report = [ordered]@{
    base = $base; review = $env:REVIEW_SHA; driver = $env:GITHUB_SHA
    tree = $tree; patches = $patches
}
$report | ConvertTo-Json -Depth 4 | Set-Content -Encoding utf8 -LiteralPath (Join-Path $evidence 'Patches.json')
"REVIEW_TREE=$tree" | Out-File -LiteralPath $env:GITHUB_ENV -Encoding utf8 -Append
