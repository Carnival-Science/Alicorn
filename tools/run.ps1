param(
    [Parameter(Position=0)][string]$Target,
    [string]$Odin,
    [string]$Output,
    [switch]$File,
    [switch]$Release,
    [switch]$WebGPU,
    [string]$AliKitRoot,
    [string[]]$OdinArgs = @(),
    [string[]]$AppArgs = @()
)

$ErrorActionPreference = 'Stop'
if ([string]::IsNullOrWhiteSpace($Target)) { throw 'Usage: .\tools\run.ps1 TARGET [-AppArgs @(...)]' }
. "$PSScriptRoot\app_tools.ps1"
$AlicornRoot = (Resolve-Path -LiteralPath (Join-Path $PSScriptRoot '..')).Path
$Resolved = Resolve-AlicornAppTarget -Target $Target -File:$File -Output $Output -AlicornRoot $AlicornRoot
$BuildArgs = @($Target)
if ($Odin) { $BuildArgs += @('-Odin', $Odin) }
if ($Output) { $BuildArgs += @('-Output', $Output) }
if ($File) { $BuildArgs += '-File' }
if ($Release) { $BuildArgs += '-Release' }
if ($WebGPU) { $BuildArgs += '-WebGPU' }
if ($AliKitRoot) { $BuildArgs += @('-AliKitRoot', $AliKitRoot) }
if ($OdinArgs.Count -gt 0) { $BuildArgs += @('-OdinArgs', $OdinArgs) }
& (Join-Path $PSScriptRoot 'build.ps1') @BuildArgs
if ($LASTEXITCODE -ne 0) { exit $LASTEXITCODE }
Push-Location $Resolved.PackageRoot
try {
    & $Resolved.Executable @AppArgs
    exit $LASTEXITCODE
} finally {
    Pop-Location
}
