param(
    [Parameter(Position=0)][string]$Target,
    [string]$Metadata,
    [string]$Odin,
    [string]$OutputDirectory,
    [switch]$File,
    [switch]$SmokeTest,
    [ValidateSet('WebGPU', 'SDL_GPU')][string]$Renderer = 'WebGPU',
    [string]$AliKitRoot,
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
if ($EffectiveRenderer -eq 'WebGPU') {
    $OdinRoot = Split-Path -Parent $Odin
    $WgpuArtifact = Join-Path $OdinRoot 'vendor\wgpu\lib\wgpu-windows-x86_64-msvc-release\lib\wgpu_native.dll'
    if (-not (Test-Path -LiteralPath $WgpuArtifact -PathType Leaf) -or (Get-Item -LiteralPath $WgpuArtifact).Length -lt 100000) {
        throw "Shared wgpu-native DLL not found at '$WgpuArtifact'. Install the pinned Windows x86-64 WebGPU runtime."
    }
    $ExpectedWgpuSha256 = '5E26249C40DCDAC43F5ADCA3195FCF40E4EC6C67472B38510165F411FCC198E7'
    $ActualWgpuSha256 = (Get-FileHash -LiteralPath $WgpuArtifact -Algorithm SHA256).Hash
    if ($ActualWgpuSha256 -ine $ExpectedWgpuSha256) {
        throw "The Odin wgpu-native DLL does not match the pinned v29.0.1.1 artifact. Expected $ExpectedWgpuSha256; got $ActualWgpuSha256."
    }
    $WgpuLicenseRoot = Join-Path $AlicornRoot 'dependencies\licenses\wgpu-native-v29.0.1.1'
    $PackageParameters['WgpuLinkage'] = 'Shared'
    $PackageParameters['WgpuArtifact'] = $WgpuArtifact
    $PackageParameters['WgpuLicenseApache'] = Join-Path $WgpuLicenseRoot 'LICENSE-APACHE.txt'
    $PackageParameters['WgpuLicenseMIT'] = Join-Path $WgpuLicenseRoot 'LICENSE-MIT.txt'
    $PackageParameters['PrivateLibraryPaths'] = @($WgpuArtifact)
}
& (Join-Path $PSScriptRoot 'package_app.ps1') @PackageParameters
exit $LASTEXITCODE
