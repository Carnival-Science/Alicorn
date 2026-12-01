<#
Checks out the AliKit revision pinned by
examples\08_control_gallery\dependencies.lock.json into .deps\alicorn-kit.

Only the Control Gallery imports AliKit; the core runtime never needs it. Run
this once after cloning, and again whenever the lock changes. It is safe to
re-run: an existing checkout is fetched and moved to the locked revision.

  .\tools\bootstrap_alikit.ps1

To build against your own AliKit checkout instead, pass -AliKitRoot PATH to the
build scripts or set ALIKIT_ROOT.
#>
param()
$ErrorActionPreference = 'Stop'
. (Join-Path $PSScriptRoot 'common.ps1')
$RepoRoot = (Resolve-Path -LiteralPath (Join-Path $PSScriptRoot '..')).Path
$Lock = Get-AliKitLock -RepoRoot $RepoRoot
$Destination = Get-AliKitDefaultRoot -RepoRoot $RepoRoot

function Invoke-Git {
    & git @args
    if ($LASTEXITCODE -ne 0) { throw "git $($args -join ' ') failed with exit code $LASTEXITCODE." }
}

if (-not (Test-Path -LiteralPath (Join-Path $Destination '.git'))) {
    if ((Test-Path -LiteralPath $Destination) -and (Get-ChildItem -LiteralPath $Destination -Force | Select-Object -First 1)) {
        throw "$Destination exists but is not a git checkout. Move it aside, or point ALIKIT_ROOT at it to use it as an override."
    }
    New-Item -ItemType Directory -Force -Path $Destination | Out-Null
    Invoke-Git -C $Destination init --quiet
    Invoke-Git -C $Destination remote add origin $Lock.repository
}
Invoke-Git -C $Destination fetch --quiet --depth 1 origin $Lock.revision
Invoke-Git -C $Destination checkout --quiet --detach $Lock.revision

$Revision = Get-GitHeadRevision -Path $Destination
if ($Revision -ne $Lock.revision) {
    throw "AliKit checkout is at $Revision after bootstrap; expected $($Lock.revision)."
}
"AliKit $Revision at $Destination"
