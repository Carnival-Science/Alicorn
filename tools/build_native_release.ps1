param(
    [string]$Odin,
    [string]$Metadata = 'examples/01_hello/package.json',
    [ValidateSet('Static', 'Shared')][string]$SDLLinkage = 'Static',
    [string]$OutputDirectory = 'out/native-package/windows-x86_64',
    [switch]$WebGPU,
    [ValidateSet('Static', 'Shared')][string]$WgpuLinkage = 'Shared',
    [ValidateSet('Static', 'Shared')][string]$AccessKitLinkage = 'Static',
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
$WgpuResolution = $null
$AccessKitRuntime = $null
$AccessKitBuildArguments = $null
if ($WebGPU) {
    $WgpuResolution = Resolve-AlicornWgpuNative -Odin $Odin
    $WgpuLibraryDirectory = Split-Path -Parent $WgpuResolution.BinaryPath
    if ($WgpuLinkage -eq 'Shared') {
        $WgpuRuntime = $WgpuResolution.BinaryPath
        $WgpuArtifact = $WgpuRuntime
    } else {
        $WgpuArtifact = Join-Path $WgpuLibraryDirectory 'wgpu_native.lib'
        if (-not (Test-Path -LiteralPath $WgpuArtifact -PathType Leaf) -or (Get-Item -LiteralPath $WgpuArtifact).Length -lt 1000000) {
            throw "Static wgpu-native library not found at '$WgpuArtifact'. Install the pinned Windows x86-64 WebGPU runtime with Odin."
        }
        $ExpectedStaticSha256 = 'C47ED51546823C02C6D33E24A58E62E0535442CA1897A17D2305B2E55DF35729'
        $ActualStaticSha256 = (Get-FileHash -LiteralPath $WgpuArtifact -Algorithm SHA256).Hash
        if ($ActualStaticSha256 -ine $ExpectedStaticSha256) {
            throw "The Odin wgpu-native static artifact does not match the pinned official v29.0.1.1 library. Expected $ExpectedStaticSha256; got $ActualStaticSha256."
        }
    }
    if ($WgpuLinkage -eq 'Static' -and $AccessKitLinkage -eq 'Static') {
        throw 'Static wgpu-native and static AccessKit both define Rust runtime symbols. Use -AccessKitLinkage Shared for a static WebGPU package.'
    }
    if ($AccessKitLinkage -eq 'Shared' -and $SDLLinkage -ne 'Shared') {
        throw 'Shared AccessKit packaging currently requires -SDLLinkage Shared.'
    }
}
if ($AccessKitLinkage -eq 'Shared' -and -not $WebGPU) {
    throw '-AccessKitLinkage Shared is currently supported only for WebGPU packages.'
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
        $AccessKit = Get-AlicornAccessKit -Linkage $AccessKitLinkage
        $AccessKitLicenseApache = Join-Path $AccessKit.Root 'LICENSE-APACHE'
        $AccessKitLicenseMIT = Join-Path $AccessKit.Root 'LICENSE-MIT'
        $AccessKitLicenseChromium = Join-Path $AccessKit.Root 'LICENSE.chromium'
        $AccessKitAuthors = Join-Path $AccessKit.Root 'AUTHORS'
        $AccessKitBindingLicense = Join-Path $AccessKit.BindingRoot 'LICENSE'
        $AccessKitBuildArguments = @($AccessKit.CompilerArguments)
        # Shared: the binding's -define:ACCESSKIT_SHARED=true and the DLL import
        # library come from the bootstrap; the DLL is bundled beside the app.
        if ($AccessKitLinkage -eq 'Shared') { $AccessKitRuntime = $AccessKit.RuntimeLibrary }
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
        if ($WebGPU -and $WgpuLinkage -eq 'Shared') {
            $BuildArgs += '-define:WGPU_SHARED=true'
        }
        if ($SDLLinkage -eq 'Static') {
            $BuildArgs += @($NativeRecipe.odin.compilerArguments)
        } else {
            $BuildArgs += @($AccessKitBuildArguments)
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
        if ($WebGPU) {
            $WgpuNotices = Join-Path $WgpuResolution.PackageRoot 'licenses'
            $PackageArgs['WgpuLinkage'] = $WgpuLinkage
            $PackageArgs['WgpuArtifact'] = $WgpuArtifact
            $PackageArgs['WgpuLicenseApache'] = Join-Path $WgpuNotices 'LICENSE-APACHE.txt'
            $PackageArgs['WgpuLicenseMIT'] = Join-Path $WgpuNotices 'LICENSE-MIT.txt'
            if (Test-Path -LiteralPath (Join-Path $WgpuNotices 'THIRD-PARTY-NOTICES.md') -PathType Leaf) {
                $PackageArgs['WgpuNoticesDirectory'] = $WgpuNotices
            }
            $PackageArgs['WgpuSupplier'] = $WgpuResolution.Supplier
            $PackageArgs['WgpuVariant'] = $WgpuResolution.Variant
            $PackageArgs['WgpuRelease'] = $WgpuResolution.Release
            $PackageArgs['WgpuSourceRevision'] = $WgpuResolution.SourceRevision
            $PackageArgs['WgpuPatches'] = @($WgpuResolution.Patches)
            $PackageArgs['WgpuBinarySha256'] = $WgpuResolution.BinarySha256
        }
        if ($SDLRuntime) { $PackageArgs['SDLRuntime'] = $SDLRuntime }
        $PrivateLibraryPaths = @($WgpuRuntime, $AccessKitRuntime) | Where-Object { $_ }
        if ($PrivateLibraryPaths.Count -gt 0) { $PackageArgs['PrivateLibraryPaths'] = $PrivateLibraryPaths }
        if (-not $SkipSmokeTest) { $PackageArgs['SmokeTest'] = $true }
        & (Join-Path $PSScriptRoot 'package_app.ps1') @PackageArgs
        if ($LASTEXITCODE -ne 0) { throw "Package creation/verification failed (exit $LASTEXITCODE)." }
    } finally { Pop-Location }
} finally {
    if ($null -eq $PreviousOdinRoot) { Remove-Item Env:ODIN_ROOT -ErrorAction SilentlyContinue }
    else { $env:ODIN_ROOT = $PreviousOdinRoot }
}
