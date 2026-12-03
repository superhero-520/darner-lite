# Reconstruct the reviewed engine changes in a disposable checkout.
$ErrorActionPreference = 'Stop'
if ($env:REVIEW_SHA -cnotmatch '\A[0-9a-f]{40}\z') { throw 'Expected a full lowercase Git SHA' }
$review = Join-Path $env:RUNNER_TEMP 'darner-phase2-patches'
$source = Join-Path $env:GITHUB_WORKSPACE 'source'
$evidence = Join-Path $env:RUNNER_TEMP 'darner-evidence'
$null = New-Item -ItemType Directory -Force -Path $evidence
$base = git -C $source rev-parse --verify HEAD
if ($LASTEXITCODE -or $base -cne $env:VERIFIED_SHA) { throw 'Wrong source checkout' }
git init -q $review
if ($LASTEXITCODE) { throw 'Could not initialize review checkout' }
git -C $review config core.autocrlf false
if ($LASTEXITCODE) { throw 'Could not preserve the patch file bytes' }
$repo = "$env:GITHUB_SERVER_URL/$env:GITHUB_REPOSITORY.git"
git -C $review fetch -q --no-tags $repo refs/heads/review/phase2
if ($LASTEXITCODE) { throw 'Could not fetch the review/phase2 branch' }
git -C $review merge-base --is-ancestor $env:REVIEW_SHA FETCH_HEAD
if ($LASTEXITCODE) { throw 'The requested SHA is outside review/phase2' }
git -C $review checkout -q --detach $env:REVIEW_SHA
if ($LASTEXITCODE) { throw 'Could not select the reviewed patch set' }

$names = @('01-adaptive-reserve.patch', '02-parked-budget.patch', '03-prelude-retry.patch', '04-close-hresult.patch')
$patches = foreach ($name in $names) {
    $path = Join-Path $review "patches/$name"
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
$report = [ordered]@{
    base = $base; review = $env:REVIEW_SHA; driver = $env:GITHUB_SHA
    tree = $tree; patches = $patches
}
$report | ConvertTo-Json -Depth 4 | Set-Content -Encoding utf8 -LiteralPath (Join-Path $evidence 'Patches.json')
"REVIEW_TREE=$tree" | Out-File -LiteralPath $env:GITHUB_ENV -Encoding utf8 -Append
