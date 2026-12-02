param(
    [string]$Odin,
    [string]$Metadata = 'examples/01_hello/package.json',
    [ValidateSet('Static', 'Shared')][string]$SDLLinkage = 'Static',
    [string]$OutputDirectory = 'out/native-package/windows-x86_64',
    [switch]$WebGPU,
    [switch]$SkipSmokeTest
)

$ErrorActionPreference = 'Stop'
. "$PSScriptRoot\common.ps1"
$Odin = Resolve-AlicornOdin -Requested $Odin
$RepoRoot = (Resolve-Path -LiteralPath (Join-Path $PSScriptRoot '..')).Path
$MetadataPath = Join-Path $RepoRoot $Metadata
if (-not (Test-Path -LiteralPath $MetadataPath -PathType Leaf)) { throw "Metadata file not found: '$MetadataPath'." }
$App = Get-Content -LiteralPath $MetadataPath -Raw | ConvertFrom-Json
if ([string]::IsNullOrWhiteSpace([string]$App.odinPackage)) { throw 'Metadata must define odinPackage for the build helper.' }
$AppPackage = Join-Path $RepoRoot ([string]$App.odinPackage)
$OutRoot = Join-Path $RepoRoot 'out\native-package'
New-Item -ItemType Directory -Force -Path $OutRoot | Out-Null
$WgpuRuntime = $null
if ($WebGPU) {
    $WgpuRuntime = Join-Path (Split-Path -Parent $Odin) 'vendor\wgpu\lib\wgpu-windows-x86_64-msvc-release\lib\wgpu_native.dll'
    if (-not (Test-Path -LiteralPath $WgpuRuntime -PathType Leaf) -or (Get-Item -LiteralPath $WgpuRuntime).Length -lt 100000) {
        throw "Shared wgpu-native DLL not found at '$WgpuRuntime'. Install the pinned Windows x86-64 WebGPU runtime with Odin."
    }
    $ExpectedWgpuSha256 = '5E26249C40DCDAC43F5ADCA3195FCF40E4EC6C67472B38510165F411FCC198E7'
    $ActualWgpuSha256 = (Get-FileHash -LiteralPath $WgpuRuntime -Algorithm SHA256).Hash
    if ($ActualWgpuSha256 -ine $ExpectedWgpuSha256) {
        throw "The Odin wgpu-native DLL does not match the pinned v29.0.1.1 artifact. Expected $ExpectedWgpuSha256; got $ActualWgpuSha256."
    }
}

$SDLRuntime = $null
$SDLVersion = ''
$SDLLicense = Join-Path (Split-Path -Parent $Odin) 'vendor\sdl3\LICENSE.txt'
$NativeRecipe = $null
$AccessKit = $null
$AccessKitLicenseApache = $null
$AccessKitLicenseMIT = $null
$AccessKitLicenseChromium = $null
$AccessKitAuthors = $null
$AccessKitBindingLicense = $null
$PreviousOdinRoot = $env:ODIN_ROOT
try {
    if ($SDLLinkage -eq 'Static') {
        Import-Module (Join-Path $PSScriptRoot 'native_link.psm1') -Force -ErrorAction Stop
        $NativeRecipe = New-AlicornWindowsStaticLinkRecipe -Odin $Odin
        $SDLVersion = $NativeRecipe.artifacts.sdl.version
        $SDLLicense = $NativeRecipe.artifacts.sdl.license
        $AccessKitLicenseApache = $NativeRecipe.artifacts.accesskit.licenses[0]
        $AccessKitLicenseMIT = $NativeRecipe.artifacts.accesskit.licenses[1]
        $AccessKitLicenseChromium = $NativeRecipe.artifacts.accesskit.notices.chromium
        $AccessKitAuthors = $NativeRecipe.artifacts.accesskit.notices.authors
        $AccessKitBindingLicense = $NativeRecipe.artifacts.accesskit.notices.bindingLicense
        $env:ODIN_ROOT = $NativeRecipe.environment.ODIN_ROOT
    } else {
        $AccessKit = Get-AlicornAccessKit
        $AccessKitLicenseApache = Join-Path $AccessKit.Root 'LICENSE-APACHE'
        $AccessKitLicenseMIT = Join-Path $AccessKit.Root 'LICENSE-MIT'
        $AccessKitLicenseChromium = Join-Path $AccessKit.Root 'LICENSE.chromium'
        $AccessKitAuthors = Join-Path $AccessKit.Root 'AUTHORS'
        $AccessKitBindingLicense = Join-Path $AccessKit.BindingRoot 'LICENSE'
        $SDLRuntime = Join-Path (Split-Path -Parent $Odin) 'vendor\sdl3\SDL3.dll'
        if (-not (Test-Path -LiteralPath $SDLRuntime -PathType Leaf)) { throw "SDL3.dll not found at '$SDLRuntime'." }
        if ((Get-Item -LiteralPath $SDLRuntime).Length -lt 100000) { throw 'SDK SDL3.dll is a Git LFS pointer, not a runtime.' }
        $VersionInfo = [Diagnostics.FileVersionInfo]::GetVersionInfo($SDLRuntime)
        if ($VersionInfo.ProductMajorPart -lt 1) { throw "Cannot determine SDL version from '$SDLRuntime'." }
        $SDLVersion = '{0}.{1}.{2}' -f $VersionInfo.ProductMajorPart, $VersionInfo.ProductMinorPart, $VersionInfo.ProductBuildPart
        if (-not (Test-Path -LiteralPath $SDLLicense -PathType Leaf)) { throw "SDL license missing from '$SDLLicense'." }
    }

    Push-Location $RepoRoot
    try {
        $BuiltExecutable = Join-Path $OutRoot ($App.executableName + '.exe')
        $BuildArgs = @('build', $AppPackage, "-collection:alicorn=$RepoRoot", "-out:$BuiltExecutable", '-o:speed')
        if ($WebGPU) {
            # AccessKit and static wgpu-native currently duplicate Rust runtime
            # symbols. Package the SDK-matched shared wgpu-native DLL instead.
            $BuildArgs += '-define:WGPU_SHARED=true'
        }
        if ($SDLLinkage -eq 'Static') {
            $BuildArgs += @($NativeRecipe.odin.compilerArguments)
        } else {
            $BuildArgs += @($AccessKit.CompilerArguments)
        }
        & $Odin @BuildArgs
        if ($LASTEXITCODE -ne 0) { throw "Odin release build failed (exit $LASTEXITCODE)." }

        $PackageArgs = @{
            Executable = $BuiltExecutable
            Metadata = $MetadataPath
            SDLLinkage = $SDLLinkage
            SDLVersion = $SDLVersion
            OutputDirectory = (Join-Path $RepoRoot $OutputDirectory)
            SDLLicense = $SDLLicense
            AccessKitLicenseApache = $AccessKitLicenseApache
            AccessKitLicenseMIT = $AccessKitLicenseMIT
            AccessKitLicenseChromium = $AccessKitLicenseChromium
            AccessKitAuthors = $AccessKitAuthors
            AccessKitBindingLicense = $AccessKitBindingLicense
        }
        if ($SDLRuntime) { $PackageArgs['SDLRuntime'] = $SDLRuntime }
        if ($WgpuRuntime) { $PackageArgs['PrivateLibraryPaths'] = @($WgpuRuntime) }
        if (-not $SkipSmokeTest) { $PackageArgs['SmokeTest'] = $true }
        & (Join-Path $PSScriptRoot 'package_app.ps1') @PackageArgs
        if ($LASTEXITCODE -ne 0) { throw "Package creation/verification failed (exit $LASTEXITCODE)." }
    } finally { Pop-Location }
} finally {
    if ($null -eq $PreviousOdinRoot) { Remove-Item Env:ODIN_ROOT -ErrorAction SilentlyContinue }
    else { $env:ODIN_ROOT = $PreviousOdinRoot }
}
