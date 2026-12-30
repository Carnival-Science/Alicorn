param(
    [Parameter(Position=0)][string]$Target,
    [string]$Metadata,
    [string]$Odin,
    [string]$OutputDirectory,
    [switch]$File,
    [switch]$SmokeTest,
    [ValidateSet('WebGPU', 'SDL_GPU')][string]$Renderer = 'WebGPU',
    [string[]]$OdinArgs = @()
)

$ErrorActionPreference = 'Stop'
if ([string]::IsNullOrWhiteSpace($Target)) { throw 'Usage: .\tools\package.ps1 TARGET [-Metadata package.json] [-Odin PATH] [-OutputDirectory DIR] [-Renderer WebGPU|SDL_GPU]' }
. "$PSScriptRoot\app_tools.ps1"
$AlicornRoot = (Resolve-Path -LiteralPath (Join-Path $PSScriptRoot '..')).Path
$Resolved = Resolve-AlicornAppTarget -Target $Target -File:$File -AlicornRoot $AlicornRoot
$Odin = Resolve-AlicornOdin -Requested $Odin
$EffectiveRenderer = Get-AlicornRendererName -Arguments @($OdinArgs) -Renderer $Renderer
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
    Renderer = $EffectiveRenderer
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
if ($EffectiveRenderer -eq 'WebGPU') {
    $WgpuResolution = Resolve-AlicornWgpuNative -Odin $Odin
    $WgpuArtifact = $WgpuResolution.BinaryPath
    if (-not (Test-Path -LiteralPath $WgpuArtifact -PathType Leaf) -or (Get-Item -LiteralPath $WgpuArtifact).Length -lt 100000) {
        throw "Shared wgpu-native DLL not resolved from the pinned manifest at '$WgpuArtifact'."
    }
    $WgpuLicenseRoot = Join-Path $WgpuResolution.PackageRoot 'licenses'
    $PackageParameters['WgpuLinkage'] = 'Shared'
    $PackageParameters['WgpuArtifact'] = $WgpuArtifact
    $PackageParameters['WgpuLicenseApache'] = Join-Path $WgpuLicenseRoot 'LICENSE-APACHE.txt'
    $PackageParameters['WgpuLicenseMIT'] = Join-Path $WgpuLicenseRoot 'LICENSE-MIT.txt'
    if (Test-Path -LiteralPath (Join-Path $WgpuLicenseRoot 'THIRD-PARTY-NOTICES.md') -PathType Leaf) {
        $PackageParameters['WgpuNoticesDirectory'] = $WgpuLicenseRoot
    }
    $PackageParameters['WgpuSupplier'] = $WgpuResolution.Supplier
    $PackageParameters['WgpuVariant'] = $WgpuResolution.Variant
    $PackageParameters['WgpuRelease'] = $WgpuResolution.Release
    $PackageParameters['WgpuSourceRevision'] = $WgpuResolution.SourceRevision
    $PackageParameters['WgpuPatches'] = @($WgpuResolution.Patches)
    $PackageParameters['WgpuBinarySha256'] = $WgpuResolution.BinarySha256
    $PackageParameters['PrivateLibraryPaths'] = @($WgpuArtifact)
}
& (Join-Path $PSScriptRoot 'package_app.ps1') @PackageParameters
exit $LASTEXITCODE
