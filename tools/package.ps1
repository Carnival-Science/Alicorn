param(
    [Parameter(Position=0)][string]$Target,
    [string]$Metadata,
    [string]$Odin,
    [string]$OutputDirectory,
    [switch]$File,
    [switch]$SmokeTest,
    [string]$AliKitRoot,
    [string[]]$OdinArgs = @()
)

$ErrorActionPreference = 'Stop'
if ([string]::IsNullOrWhiteSpace($Target)) { throw 'Usage: .\tools\package.ps1 TARGET [-Metadata package.json] [-Odin PATH] [-OutputDirectory DIR]' }
. "$PSScriptRoot\app_tools.ps1"
if (Test-AlicornWgpuShared -Arguments $OdinArgs) {
    throw 'The consumer package wrapper currently packages SDL_GPU applications. Use the WebGPU-aware native release helper for WebGPU packages.'
}
$AlicornRoot = (Resolve-Path -LiteralPath (Join-Path $PSScriptRoot '..')).Path
$Resolved = Resolve-AlicornAppTarget -Target $Target -File:$File -AlicornRoot $AlicornRoot
if ([string]::IsNullOrWhiteSpace($Metadata)) { $Metadata = Join-Path $Resolved.PackageRoot 'package.json' }
$Metadata = [IO.Path]::GetFullPath($Metadata)
if (-not (Test-Path -LiteralPath $Metadata -PathType Leaf)) { throw "Package metadata not found: '$Metadata'." }
$PackageInfo = Get-Content -LiteralPath $Metadata -Raw | ConvertFrom-Json
if ([string]::IsNullOrWhiteSpace([string]$PackageInfo.executableName)) { throw "Package metadata '$Metadata' is missing executableName." }
if ([string]::IsNullOrWhiteSpace($OutputDirectory)) {
    $OutputDirectory = Join-Path $Resolved.PackageRoot (Join-Path 'dist' $PackageInfo.executableName)
}
$OutputDirectory = [IO.Path]::GetFullPath($OutputDirectory)

$BuildParameters = @{
    Target = $Target
    Output = $Resolved.Executable
    Release = $true
    Odin = $Odin
    File = $File
    AliKitRoot = $AliKitRoot
    OdinArgs = @($OdinArgs)
}
& (Join-Path $PSScriptRoot 'build.ps1') @BuildParameters
if ($LASTEXITCODE -ne 0) { exit $LASTEXITCODE }

$PackageParameters = @{
    Executable = $Resolved.Executable
    Metadata = $Metadata
    SDLLinkage = 'Shared'
    OutputDirectory = $OutputDirectory
    Odin = $Odin
    SmokeTest = $SmokeTest
}
& (Join-Path $PSScriptRoot 'package_app.ps1') @PackageParameters
exit $LASTEXITCODE
