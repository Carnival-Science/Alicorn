param(
    [string]$Odin,
    [switch]$Explicit,
    [switch]$Manual,
    [switch]$BuildOnly
)

# Real-window acceptance for #304: wakes are delivered to one native window at a
# time and the per-window request/callback/build counts are printed.
$ErrorActionPreference = 'Stop'
. "$PSScriptRoot\common.ps1"
$Odin = Resolve-AlicornOdin -Requested $Odin
$RepoRoot = (Resolve-Path -LiteralPath (Join-Path $PSScriptRoot '..')).Path
$OutputRoot = Join-Path $RepoRoot 'out\secondary-wake-policy'
$Executable = Join-Path $OutputRoot 'AlicornSecondaryWakePolicy.exe'
$AccessKit = Get-AlicornAccessKit

New-Item -ItemType Directory -Force -Path $OutputRoot | Out-Null
Push-Location $RepoRoot
try {
    & $Odin build tests\fixtures\secondary_wake_policy "-collection:alicorn=$RepoRoot" @($AccessKit.CompilerArguments) "-out:$Executable"
    if ($LASTEXITCODE -ne 0) { throw "Secondary wake-policy fixture build failed (exit $LASTEXITCODE)." }
    $SDL = Join-Path (Split-Path -Parent $Odin) 'vendor\sdl3\SDL3.dll'
    if (-not (Test-Path -LiteralPath $SDL -PathType Leaf)) { throw "SDL3.dll not found at '$SDL'." }
    Copy-Item -LiteralPath $SDL -Destination (Join-Path $OutputRoot 'SDL3.dll') -Force
    if ($BuildOnly) { exit 0 }
    $Arguments = @()
    if ($Explicit) { $Arguments += '--explicit' }
    if ($Manual) { $Arguments += '--manual' }
    & $Executable @Arguments
    exit $LASTEXITCODE
} finally {
    Pop-Location
}
