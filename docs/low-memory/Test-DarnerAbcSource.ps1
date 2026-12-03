# Check source recovery from a locally held checkout. No Cargo build or GPU required.
[CmdletBinding()]
param([Parameter(Mandatory)][string]$Source, [string]$ReviewSource, [string]$Archive)
$ErrorActionPreference='Stop'
$root=Join-Path ([IO.Path]::GetTempPath()) ([guid]::NewGuid().ToString('N'))
$tool=Join-Path $PSScriptRoot 'Build-DarnerAbc.ps1'
try {
    $fixed=& $tool -Source $Source -ReviewSource $ReviewSource -Archive $Archive -Out (Join-Path $root 'patches') -PrepareOnly -FromPatches
    if ($fixed.sides.A.tree -cne '0d0d28ab4e5772dd6f41e8feb194de3bd7775e15' -or $fixed.sides.B.tree -cne '6e00fd416b073cd619b7430d8d08d9ea7e6176c1' -or
        $fixed.sides.C.tree -cne 'b375e8de0287b93d6ca0892fdf5d79dc3eba3730' -or $fixed.sides.C.mode -cne 'reviewed-patches') { throw 'Pinned A/B or reconstructed C tree differs.' }
    $sha='f1505c0121141e0fecdf07ed81ea80988fe55933'
    & git -C $Source cat-file -e "${sha}^{commit}" 2>$null
    if (!$LASTEXITCODE) {
        $direct=& $tool -Source $Source -Archive $Archive -ReviewSource $ReviewSource -Out (Join-Path $root 'direct') -PrepareOnly
        if ($direct.sides.C.mode -cne 'commit' -or $direct.sides.C.head -cne $sha -or $direct.sides.C.gpuTree -cne $fixed.sides.C.gpuTree) { throw 'Local candidate differs from the four reviewed engine patches.' }
        Write-Host 'PASS: direct and reconstructed C GPU trees match.'
    }
    Write-Host 'PASS: exact frozen A/B source trees and all four patch hashes reproduce the native C engine tree.'
} finally { if(Test-Path -LiteralPath $root){Remove-Item -LiteralPath $root -Recurse -Force} }
