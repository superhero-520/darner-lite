# Build fixed revisions using source the operator already holds.
[CmdletBinding()]
param([Parameter(Mandatory)][string]$Source, [Parameter(Mandatory)][string]$Out,
    [string]$ReviewSource, [string]$Archive, [string]$ExpectedGpu, [ValidateRange(0,1024)][int]$ExpectedRamGiB=0,
    [switch]$PrepareOnly, [switch]$FromPatches)
$ErrorActionPreference = 'Stop'
function Checked($program, [string[]]$arguments) {
    & $program @arguments
    if ($LASTEXITCODE) { throw "$program $($arguments[0]) exited with $LASTEXITCODE." }
}
function Has-Commit($repo, $sha) {
    & git -C $repo cat-file -e "${sha}^{commit}" 2>$null
    $LASTEXITCODE -eq 0
}
function Save-Json($path, $value) {
    $temp = "$path.new"
    $value | ConvertTo-Json -Depth 8 | Set-Content -LiteralPath $temp -Encoding UTF8
    if ([IO.File]::Exists($path)) { [IO.File]::Replace($temp,$path,"$path.prev") }
    else { [IO.File]::Move($temp,$path) }
}
$versions = [ordered]@{ A='68cb7c85677733919455b75e8c8ea06821ea3177'; B='48462cedd2d9c1f7d26aa758cebb784ab62d2efe'; C='f1505c0121141e0fecdf07ed81ea80988fe55933' }
$base = '43eaf1418b271a7f21d649ecd478206f94fe8881'
$legacy = @{ round1='cc4aa6f12cdae6b36742a6e2c6354063f0cc8936'; phase2='674e7a5d18b47bf9b19777a2fb0d5ddde105b437' }
$round1 = [ordered]@{ 'round1.diff'='F357F24ADFE6EAC9509F1FF149B53220D7854806AE1447DC2F38E38612B38475' }
$engineTree = '73d4da178b063a633f847a661a9a82951bfc36ff'
$patches = [ordered]@{
    '01-adaptive-reserve.patch'='9CDAD4A08266EC045164554EBB520C52703ADE2074D8A7A9AFE5164F54818B3B'
    '02-parked-budget.patch'='9A4AD3A6A3F2D049E51674D0CF8B73218B0C22DD20F67848C849D34F64541484'
    '03-prelude-retry.patch'='2A2CA8C46056F4CCBE3D6093203280F3B031FD75DDFE5AA99BE6BB97D8EA9856'
    '04-close-hresult.patch'='DEA6A264C7C1BC5ED23BABF94E58A7AE7B4E34497E23C27D22A23A006EAB5A51'
}
$repo = (Get-Item -LiteralPath $Source).FullName
if (!$ReviewSource) { $ReviewSource = $repo } else { $ReviewSource = (Get-Item -LiteralPath $ReviewSource).FullName }
$archives=@()
if ($Archive) { $archives += (Get-Item -LiteralPath $Archive).FullName }
$archives += (Join-Path $repo 'docs/low-memory/archive'),(Join-Path $PSScriptRoot 'archive')
function Resolve-Patch($phase,$name,$digest,$src) {
    $path=$null
    foreach ($arc in $archives) {
        foreach ($fileName in "$name.txt",$name) {
            $candidate=Join-Path $arc "$phase/patches/$fileName"
            if(Test-Path -LiteralPath $candidate -PathType Leaf) { $path=$candidate; break }
        }
        if ($path) { break }
    }
    if (!$path -and (Has-Commit $ReviewSource $legacy[$phase])) {
        $stage=Join-Path $src ".git/patch-$name"
        $null=New-Item -ItemType Directory -Path $stage
        $zip=Join-Path $stage 'source.zip'
        Checked git @('-C',$ReviewSource,'archive','--format=zip','-o',$zip,$legacy[$phase],"patches/$name") | Out-Host
        Expand-Archive -LiteralPath $zip -DestinationPath $stage
        $path=Join-Path $stage "patches/$name"
    }
    if (!$path) { throw "Missing $phase/patches/$name.txt. Use a main checkout with docs/low-memory/archive or supply -Archive." }
    if ((Get-FileHash -LiteralPath $path).Hash -cne $digest) { throw "Unexpected reviewed patch bytes: $name" }
    $path
}
$root = $ExecutionContext.SessionState.Path.GetUnresolvedProviderPathFromPSPath($Out)
$null = New-Item -ItemType Directory -Force -Path $root
$marker=Join-Path $root 'darner-abc-build.txt'
if (!(Test-Path -LiteralPath $marker)) {
    if (@(Get-ChildItem -LiteralPath $root -Force).Count) { throw 'Use an empty build output directory.' }
    'darner-abc-build-1' | Set-Content -LiteralPath $marker -Encoding ascii
} elseif ((Get-Content -LiteralPath $marker -TotalCount 1) -cne 'darner-abc-build-1') { throw 'Unrecognized build output directory.' }
$toolchain = '1.98.1-x86_64-pc-windows-msvc'
$target = 'x86_64-pc-windows-msvc'
$preflight = [ordered]@{}
if (!$PrepareOnly) {
    if ($env:OS -ne 'Windows_NT' -or ![Environment]::Is64BitProcess) { throw 'Use 64-bit Windows PowerShell or PowerShell 7 on Windows x64.' }
    if (!(Get-Command cl.exe -ErrorAction SilentlyContinue) -or !$env:WindowsSdkDir) {
        $vswhere = "${env:ProgramFiles(x86)}\Microsoft Visual Studio\Installer\vswhere.exe"
        $vs = Checked $vswhere @('-latest','-products','*','-requires','Microsoft.VisualStudio.Component.VC.Tools.x86.x64','-property','installationPath')
        if (!$vs) { throw 'Install Visual Studio x64 C++ tools with the Windows SDK.' }
        & (Join-Path $vs 'Common7\Tools\Launch-VsDevShell.ps1') -Arch amd64 -HostArch amd64 -SkipAutomaticLocation | Out-Host
    }
    if (!$env:WindowsSdkDir -or !$env:WindowsSDKVersion) { throw 'Missing Windows SDK environment.' }
    $sdk = $env:WindowsSDKVersion.TrimEnd('\','/')
    foreach ($file in "Include/$sdk/um/d3d12.h","Lib/$sdk/um/x64/d3d12.lib","Lib/$sdk/um/x64/dxgi.lib") {
        if (!(Test-Path -LiteralPath (Join-Path $env:WindowsSdkDir $file))) { throw "Missing SDK component: $file" }
    }
    $preflight.msvc = (Get-Item (Get-Command cl.exe -CommandType Application).Source).VersionInfo.FileVersion
    $preflight.linker = (Get-Item (Get-Command link.exe -CommandType Application).Source).VersionInfo.FileVersion
    $preflight.sdk = $sdk
    $preflight.rust = (Checked rustup @('run',$toolchain,'rustc','-Vv')) -join "`n"
    $preflight.cargo = Checked rustup @('run',$toolchain,'cargo','-V')
    $preflight.adapters = @(Get-CimInstance Win32_VideoController | Sort-Object DeviceID | Select-Object Name,DriverVersion)
    $preflight.systemRamBytes = (Get-CimInstance Win32_ComputerSystem).TotalPhysicalMemory
    $preflight.installedRamBytes = (Get-CimInstance Win32_PhysicalMemory | Measure-Object Capacity -Sum).Sum
    $preflight.os = [Environment]::OSVersion.VersionString
    if (!$preflight.adapters.Count) { throw 'Windows did not enumerate a display adapter.' }
    if ($ExpectedGpu -and !@($preflight.adapters | Where-Object { $_.Name.IndexOf($ExpectedGpu,[StringComparison]::OrdinalIgnoreCase) -ge 0 }).Count) { throw "Expected GPU was not found by Windows: $ExpectedGpu" }
    $capacity=if($preflight.installedRamBytes){$preflight.installedRamBytes}else{$preflight.systemRamBytes}
    if ($ExpectedRamGiB -and ([Math]::Abs($capacity/1GB - $ExpectedRamGiB) -gt 1)) { throw 'Installed RAM differs from the requested class (1 GiB tolerance).' }
}
$build = [ordered]@{ versions=$versions; preflight=$preflight; sides=[ordered]@{} }
foreach ($side in $versions.Keys) {
    $dir = Join-Path $root $side
    $null = New-Item -ItemType Directory -Force -Path $dir
    $record = Join-Path $dir 'build.json'
    $exe = Join-Path $dir 'darner.exe'
    if (!$PrepareOnly -and (Test-Path -LiteralPath $record)) {
        $previous = Get-Content -Raw -LiteralPath $record | ConvertFrom-Json
        if ($previous.revision -cne $versions[$side] -or (Get-FileHash -LiteralPath $exe).Hash -cne $previous.sha256) { throw "$side build checkpoint does not match its executable." }
        $previous.exe = $exe
        $build.sides[$side] = $previous
        continue
    }
    $commit = $versions[$side]
    $replay = $side -ne 'A' -and ($FromPatches -or !(Has-Commit $repo $commit))
    if ($replay) { $commit = if ($side -eq 'B') { $versions.A } else { $base } }
    if (!(Has-Commit $repo $commit)) { throw "The local source checkout lacks $side source commit $commit." }
    $src = Join-Path $dir ("source-" + [guid]::NewGuid().ToString('N'))
    # Local clone with a private index. The operator's checkout and branches are untouched.
    Checked git @('clone','--quiet','--no-checkout','--shared','--',$repo,$src) | Out-Host
    Checked git @('-C',$src,'config','core.autocrlf','false') | Out-Host
    Checked git @('-C',$src,'checkout','-q','--detach',$commit) | Out-Host
    if ($replay -and $side -eq 'B') {
        $path=Resolve-Patch 'round1' 'round1.diff' $round1['round1.diff'] $src
        Checked git @('-C',$src,'apply','--index','--whitespace=nowarn','--',$path) | Out-Host
    } elseif ($replay) {
        foreach ($name in $patches.Keys) {
            $path=Resolve-Patch 'phase2' $name $patches[$name] $src
            Checked git @('-C',$src,'apply','--index','--whitespace=nowarn','--include=crates/darner-gpu/src/host.rs','--include=crates/darner-gpu/src/pool.rs','--include=crates/darner-gpu/src/resource/park.rs','--',$path) | Out-Host
        }
    }
    $tree = Checked git @('-C',$src,'write-tree')
    $engine = Checked git @('-C',$src,'rev-parse',"${tree}:crates/darner-gpu/src")
    if ($side -eq 'B' -and $tree -cne '6e00fd416b073cd619b7430d8d08d9ea7e6176c1') { throw 'The recovered frozen B tree differs.' }
    if ($side -eq 'C' -and ($engine -cne $engineTree -or ($replay -and $tree -cne 'b375e8de0287b93d6ca0892fdf5d79dc3eba3730'))) { throw 'The recovered phase-two tree does not match the native CI tree.' }
    $meta = [ordered]@{ revision=$versions[$side]; head=$commit; tree=$tree; gpuTree=$engine; mode=$(if ($replay) {'reviewed-patches'} else {'commit'}); sha256=$null; exe=$exe; toolchain=$toolchain }
    if (!$PrepareOnly) {
        $prior = $env:CARGO_TARGET_DIR
        Push-Location -LiteralPath $src
        try {
            $env:CARGO_TARGET_DIR = Join-Path $dir 'target'
            Checked rustup @('run',$toolchain,'cargo','build','--release','--locked','--target',$target,'-p','darner') | Out-Host
            Copy-Item -LiteralPath (Join-Path $env:CARGO_TARGET_DIR "$target/release/darner.exe") -Destination $exe -Force
            $null = Checked $exe @('--version')
            $meta.sha256 = (Get-FileHash -LiteralPath $exe).Hash
            Save-Json $record $meta
        } finally { $env:CARGO_TARGET_DIR = $prior; Pop-Location }
    }
    $build.sides[$side] = $meta
}
Save-Json (Join-Path $root $(if ($PrepareOnly) {'prepared.json'} else {'build.json'})) $build
[pscustomobject]$build
