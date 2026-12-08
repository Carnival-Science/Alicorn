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
$AccessKitRuntime = $null
$AccessKitBuildArguments = $null
if ($WebGPU) {
    $WgpuLibraryDirectory = Join-Path (Split-Path -Parent $Odin) 'vendor\wgpu\lib\wgpu-windows-x86_64-msvc-release\lib'
    if ($WgpuLinkage -eq 'Shared') {
        $WgpuRuntime = Join-Path $WgpuLibraryDirectory 'wgpu_native.dll'
        if (-not (Test-Path -LiteralPath $WgpuRuntime -PathType Leaf) -or (Get-Item -LiteralPath $WgpuRuntime).Length -lt 100000) {
            throw "Shared wgpu-native DLL not found at '$WgpuRuntime'. Install the pinned Windows x86-64 WebGPU runtime with Odin."
        }
        $ExpectedWgpuSha256 = '5E26249C40DCDAC43F5ADCA3195FCF40E4EC6C67472B38510165F411FCC198E7'
        $WgpuArtifact = $WgpuRuntime
    } else {
        $WgpuArtifact = Join-Path $WgpuLibraryDirectory 'wgpu_native.lib'
        if (-not (Test-Path -LiteralPath $WgpuArtifact -PathType Leaf) -or (Get-Item -LiteralPath $WgpuArtifact).Length -lt 1000000) {
            throw "Static wgpu-native library not found at '$WgpuArtifact'. Install the pinned Windows x86-64 WebGPU runtime with Odin."
        }
        $ExpectedWgpuSha256 = 'C47ED51546823C02C6D33E24A58E62E0535442CA1897A17D2305B2E55DF35729'
    }
    $ActualWgpuSha256 = (Get-FileHash -LiteralPath $WgpuArtifact -Algorithm SHA256).Hash
    if ($ActualWgpuSha256 -ine $ExpectedWgpuSha256) {
        throw "The Odin wgpu-native $WgpuLinkage artifact does not match the pinned v29.0.1.1 artifact. Expected $ExpectedWgpuSha256; got $ActualWgpuSha256."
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
        $AccessKit = Get-AlicornAccessKit
        $AccessKitLicenseApache = Join-Path $AccessKit.Root 'LICENSE-APACHE'
        $AccessKitLicenseMIT = Join-Path $AccessKit.Root 'LICENSE-MIT'
        $AccessKitLicenseChromium = Join-Path $AccessKit.Root 'LICENSE.chromium'
        $AccessKitAuthors = Join-Path $AccessKit.Root 'AUTHORS'
        $AccessKitBindingLicense = Join-Path $AccessKit.BindingRoot 'LICENSE'
        $AccessKitBuildArguments = @($AccessKit.CompilerArguments)
        if ($AccessKitLinkage -eq 'Shared') {
            $AccessKitSharedDirectory = Join-Path $AccessKit.Root 'lib\windows\x86_64\msvc\shared'
            $AccessKitRuntime = Join-Path $AccessKitSharedDirectory 'accesskit.dll'
            $AccessKitImportLibrary = Join-Path $AccessKitSharedDirectory 'accesskit.lib'
            # The pinned bootstrap verifies the whole release archive but expands
            # only the static library, so take the shared pair from that archive.
            Add-Type -AssemblyName System.IO.Compression.FileSystem
            $AccessKitSharedHashes = @{
                'accesskit.dll' = 'd9f9d834eb0a86c799044800065887749397e2343f37681d38f9725535beaa63'
                'accesskit.lib' = '2694f59a62376cbb608fd85a99bc5912cbd561dfc7a503db8f83cd9313543b0d'
            }
            New-Item -ItemType Directory -Force -Path $AccessKitSharedDirectory | Out-Null
            $AccessKitZip = [IO.Compression.ZipFile]::OpenRead($AccessKit.Archive)
            try {
                foreach ($Name in $AccessKitSharedHashes.Keys) {
                    $Destination = Join-Path $AccessKitSharedDirectory $Name
                    $Expected = $AccessKitSharedHashes[$Name]
                    if ((Test-Path -LiteralPath $Destination -PathType Leaf) -and
                        (Get-FileHash -LiteralPath $Destination -Algorithm SHA256).Hash -ieq $Expected) { continue }
                    $Entry = $AccessKitZip.GetEntry("accesskit-c-0.23.1/lib/windows/x86_64/msvc/shared/$Name")
                    if (-not $Entry) { throw "Verified AccessKit archive has no shared '$Name'." }
                    [IO.Compression.ZipFileExtensions]::ExtractToFile($Entry, $Destination, $true)
                    if ((Get-FileHash -LiteralPath $Destination -Algorithm SHA256).Hash -ine $Expected) {
                        Remove-Item -LiteralPath $Destination -Force
                        throw "Pinned AccessKit shared artifact hash mismatch: '$Name'."
                    }
                }
            } finally { $AccessKitZip.Dispose() }
            $AccessKitBuildArguments = @(
                "-collection:accesskit=$($AccessKit.BindingRoot)",
                "-collection:accesskit_c=$AccessKitSharedDirectory",
                "-extra-linker-flags:$($AccessKit.LinkerFlags)"
            )
        }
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
            $WgpuLicenseRoot = Join-Path $RepoRoot 'dependencies\licenses\wgpu-native-v29.0.1.1'
            $PackageArgs['WgpuLinkage'] = $WgpuLinkage
            $PackageArgs['WgpuArtifact'] = $WgpuArtifact
            $PackageArgs['WgpuLicenseApache'] = Join-Path $WgpuLicenseRoot 'LICENSE-APACHE.txt'
            $PackageArgs['WgpuLicenseMIT'] = Join-Path $WgpuLicenseRoot 'LICENSE-MIT.txt'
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
