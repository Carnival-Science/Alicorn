param([string]$Odin)

$ErrorActionPreference = 'Stop'
. "$PSScriptRoot\common.ps1"
$Odin = Resolve-AlicornOdin -Requested $Odin
$RepoRoot = (Resolve-Path -LiteralPath (Join-Path $PSScriptRoot '..')).Path
$OutRoot = Join-Path $RepoRoot 'out\native-package'
$Executable = Join-Path $OutRoot 'AlicornHello.exe'
$SDKRoot = Split-Path -Parent $Odin
$SDLRuntime = Join-Path $SDKRoot 'vendor\sdl3\SDL3.dll'
$SDLLicense = Join-Path $SDKRoot 'vendor\sdl3\LICENSE.txt'
$SdkWgpuRuntime = Join-Path $SDKRoot 'vendor\wgpu\lib\wgpu-windows-x86_64-msvc-release\lib\wgpu_native.dll'
foreach ($Path in @($Executable, $SDLRuntime, $SDLLicense, $SdkWgpuRuntime)) {
    if (-not (Test-Path -LiteralPath $Path -PathType Leaf)) { throw "Required packaging regression-test input is missing: '$Path'." }
}

$TestRoot = Join-Path $OutRoot ('negative-audit-' + [guid]::NewGuid().ToString('N'))
New-Item -ItemType Directory -Path $TestRoot | Out-Null
$ResolvedOut = [IO.Path]::GetFullPath($OutRoot) + [IO.Path]::DirectorySeparatorChar
$ResolvedTestRoot = [IO.Path]::GetFullPath($TestRoot)
if (-not $ResolvedTestRoot.StartsWith($ResolvedOut, [StringComparison]::OrdinalIgnoreCase)) {
    throw "Refusing to use test fixture outside native-package output: '$ResolvedTestRoot'."
}

function Set-TestUInt16([byte[]]$Bytes, [int]$Offset, [uint16]$Value) {
    [Array]::Copy([BitConverter]::GetBytes($Value), 0, $Bytes, $Offset, 2)
}

function Set-TestUInt32([byte[]]$Bytes, [int]$Offset, [uint32]$Value) {
    [Array]::Copy([BitConverter]::GetBytes($Value), 0, $Bytes, $Offset, 4)
}

function New-TestPeWithImports([string]$Path, [string[]]$ImportNames) {
    # A minimal PE32+ image is enough for package_app.ps1's architecture and
    # import readers; no loader or linker is involved in this negative audit.
    [byte[]]$Bytes = New-Object byte[] 1024
    $Bytes[0] = 0x4d; $Bytes[1] = 0x5a
    Set-TestUInt32 $Bytes 0x3c 0x80
    Set-TestUInt32 $Bytes 0x80 0x00004550
    Set-TestUInt16 $Bytes 0x84 0x8664
    Set-TestUInt16 $Bytes 0x86 1
    Set-TestUInt16 $Bytes 0x94 0x00f0

    $Optional = 0x98
    Set-TestUInt16 $Bytes $Optional 0x020b
    Set-TestUInt32 $Bytes ($Optional + 108) 16
    Set-TestUInt32 $Bytes ($Optional + 120) 0x1000
    Set-TestUInt32 $Bytes ($Optional + 124) 40

    $Section = $Optional + 0x00f0
    [byte[]]$SectionName = [Text.Encoding]::ASCII.GetBytes('.rdata')
    [Array]::Copy($SectionName, 0, $Bytes, $Section, $SectionName.Length)
    Set-TestUInt32 $Bytes ($Section + 8) 0x200
    Set-TestUInt32 $Bytes ($Section + 12) 0x1000
    Set-TestUInt32 $Bytes ($Section + 16) 0x200
    Set-TestUInt32 $Bytes ($Section + 20) 0x200

    for ($Index = 0; $Index -lt $ImportNames.Count; $Index++) {
        $Descriptor = 0x200 + 20 * $Index
        $NameRva = 0x1060 + 0x40 * $Index
        $NameOffset = 0x260 + 0x40 * $Index
        Set-TestUInt32 $Bytes ($Descriptor + 12) $NameRva
        [byte[]]$ImportBytes = [Text.Encoding]::ASCII.GetBytes($ImportNames[$Index] + [char]0)
        [Array]::Copy($ImportBytes, 0, $Bytes, $NameOffset, $ImportBytes.Length)
    }
    [IO.File]::WriteAllBytes($Path, $Bytes)
}

try {
    Copy-Item -LiteralPath $SDLRuntime -Destination (Join-Path $TestRoot 'SDL3.dll')
    $Metadata = Get-Content -LiteralPath (Join-Path $RepoRoot 'examples\01_hello\package.json') -Raw | ConvertFrom-Json
    $Metadata.privateLibraries = @('SDL3.dll')
    $MetadataPath = Join-Path $TestRoot 'package.json'
    $Metadata | ConvertTo-Json -Depth 8 | Set-Content -LiteralPath $MetadataPath -Encoding utf8

    $Arguments = @{
        Executable = $Executable
        Metadata = $MetadataPath
        SDLLinkage = 'Static'
        OutputDirectory = (Join-Path $TestRoot 'package')
        SDLLicense = $SDLLicense
    }
    $Rejected = $false
    try {
        & (Join-Path $PSScriptRoot 'package_app.ps1') @Arguments
    } catch {
        if ($_.Exception.Message -match 'Static packages must not include Alicorn/SDL host DLLs') {
            $Rejected = $true
        } else {
            throw
        }
    }
    if (-not $Rejected) { throw 'The static package auditor accepted an unexpected SDL3.dll.' }
    Write-Host 'Negative audit regression passed: static mode rejects a bundled SDL3.dll.'

    $WgpuRuntime = Join-Path $TestRoot 'wgpu_native.dll'
    New-TestPeWithImports $WgpuRuntime @()
    $WgpuConsumer = Join-Path $TestRoot 'imports-wgpu-native.exe'
    New-TestPeWithImports $WgpuConsumer @('wgpu_native.dll')
    $WgpuMetadata = Get-Content -LiteralPath (Join-Path $RepoRoot 'examples\01_hello\package.json') -Raw | ConvertFrom-Json
    $WgpuMetadata.executableName = 'WgpuRuntimeFixture'
    $WgpuMetadata.privateLibraries = @()
    $WgpuMetadataPath = Join-Path $TestRoot 'wgpu-package.json'
    $WgpuMetadata | ConvertTo-Json -Depth 8 | Set-Content -LiteralPath $WgpuMetadataPath -Encoding utf8
    $WgpuPackage = Join-Path $TestRoot 'wgpu-package'
    $WgpuLicenseRoot = Join-Path $RepoRoot 'dependencies\licenses\wgpu-native-v29.0.1.1'
    & (Join-Path $PSScriptRoot 'package_app.ps1') `
        -Executable $WgpuConsumer `
        -Metadata $WgpuMetadataPath `
        -SDLLinkage Static `
        -OutputDirectory $WgpuPackage `
        -SDLLicense $SDLLicense `
        -WgpuLinkage Shared `
        -WgpuArtifact $WgpuRuntime `
        -WgpuLicenseApache (Join-Path $WgpuLicenseRoot 'LICENSE-APACHE.txt') `
        -WgpuLicenseMIT (Join-Path $WgpuLicenseRoot 'LICENSE-MIT.txt') `
        -PrivateLibraryPaths @($WgpuRuntime)
    if (-not (Test-Path -LiteralPath (Join-Path $WgpuPackage 'wgpu_native.dll') -PathType Leaf)) {
        throw 'The package builder did not copy an explicitly supplied private DLL.'
    }
    $WgpuManifest = Get-Content -LiteralPath (Join-Path $WgpuPackage 'alicorn-package.json') -Raw | ConvertFrom-Json
    if (@($WgpuManifest.dependencies.bundled.name) -notcontains 'wgpu_native.dll') {
        throw 'The package manifest omitted the explicitly supplied wgpu-native DLL.'
    }
    if ($WgpuManifest.host.wgpuNative.version -ne '29.0.1.1' -or
        $WgpuManifest.host.wgpuNative.linkage -ne 'shared' -or
        $WgpuManifest.host.wgpuNative.sourceRevision -ne '6aed50955d934ac36049ba8d002034841633ae02') {
        throw 'The package manifest omitted pinned shared wgpu-native provenance.'
    }
    $WgpuLicenseNames = @($WgpuManifest.host.wgpuNative.licenses | ForEach-Object { $_.path })
    if ($WgpuLicenseNames.Count -ne 2 -or
        $WgpuLicenseNames -notcontains 'wgpu-native-LICENSE-APACHE.txt' -or
        $WgpuLicenseNames -notcontains 'wgpu-native-LICENSE-MIT.txt') {
        throw 'The package manifest must identify both pinned wgpu-native license notices.'
    }
    foreach ($License in @($WgpuManifest.host.wgpuNative.licenses)) {
        $LicensePath = Join-Path $WgpuPackage $License.path
        if (-not (Test-Path -LiteralPath $LicensePath -PathType Leaf)) { throw "Missing packaged wgpu-native license: $($License.path)." }
        if ((Get-FileHash -LiteralPath $LicensePath -Algorithm SHA256).Hash.ToLowerInvariant() -ne $License.sha256) {
            throw "Packaged wgpu-native license hash mismatch: $($License.path)."
        }
    }

    $WgpuStaticArtifact = Join-Path $TestRoot 'wgpu_native.lib'
    [IO.File]::WriteAllBytes($WgpuStaticArtifact, [byte[]](1..64))
    $WgpuStaticConsumer = Join-Path $TestRoot 'imports-static-wgpu.exe'
    New-TestPeWithImports $WgpuStaticConsumer @()
    $WgpuStaticPackage = Join-Path $TestRoot 'wgpu-static-package'
    & (Join-Path $PSScriptRoot 'package_app.ps1') `
        -Executable $WgpuStaticConsumer `
        -Metadata $WgpuMetadataPath `
        -SDLLinkage Static `
        -OutputDirectory $WgpuStaticPackage `
        -SDLLicense $SDLLicense `
        -WgpuLinkage Static `
        -WgpuArtifact $WgpuStaticArtifact `
        -WgpuLicenseApache (Join-Path $WgpuLicenseRoot 'LICENSE-APACHE.txt') `
        -WgpuLicenseMIT (Join-Path $WgpuLicenseRoot 'LICENSE-MIT.txt')
    $WgpuStaticManifest = Get-Content -LiteralPath (Join-Path $WgpuStaticPackage 'alicorn-package.json') -Raw | ConvertFrom-Json
    if ($WgpuStaticManifest.host.wgpuNative.linkage -ne 'static' -or
        $WgpuStaticManifest.host.wgpuNative.library -ne 'wgpu_native.lib' -or
        (Test-Path -LiteralPath (Join-Path $WgpuStaticPackage 'wgpu_native.lib'))) {
        throw 'The static wgpu-native package manifest or bundle contents are incorrect.'
    }
    Write-Host 'Private library regression passed: explicit wgpu-native DLLs are bundled and audited.'

    $HelloMetadataPath = Join-Path $RepoRoot 'examples\01_hello\package.json'
    $HelloMetadata = Get-Content -LiteralPath $HelloMetadataPath -Raw | ConvertFrom-Json
    if ($null -ne $HelloMetadata.PSObject.Properties['smokeArguments']) {
        throw 'The default-smoke regression requires Example 01 metadata to omit smokeArguments.'
    }
    $AccessKit = Get-AlicornAccessKit
    $AccessKitApache = Join-Path $AccessKit.Root 'LICENSE-APACHE'
    $AccessKitMIT = Join-Path $AccessKit.Root 'LICENSE-MIT'
    $AccessKitChromium = Join-Path $AccessKit.Root 'LICENSE.chromium'
    $AccessKitAuthors = Join-Path $AccessKit.Root 'AUTHORS'
    $AccessKitBindingLicense = Join-Path $AccessKit.BindingRoot 'LICENSE'
    $SDLVersionInfo = [Diagnostics.FileVersionInfo]::GetVersionInfo($SDLRuntime)
    $HelloSmokePackage = Join-Path $TestRoot 'hello-default-smoke'
    $WgpuLicenseRoot = Join-Path $RepoRoot 'dependencies\licenses\wgpu-native-v29.0.1.1'
    & (Join-Path $PSScriptRoot 'package_app.ps1') `
        -Executable $Executable `
        -Metadata $HelloMetadataPath `
        -SDLLinkage Shared `
        -SDLRuntime $SDLRuntime `
        -SDLVersion ('{0}.{1}.{2}' -f $SDLVersionInfo.ProductMajorPart, $SDLVersionInfo.ProductMinorPart, $SDLVersionInfo.ProductBuildPart) `
        -OutputDirectory $HelloSmokePackage `
        -SDLLicense $SDLLicense `
        -AccessKitLicenseApache $AccessKitApache `
        -AccessKitLicenseMIT $AccessKitMIT `
        -AccessKitLicenseChromium $AccessKitChromium `
        -AccessKitAuthors $AccessKitAuthors `
        -AccessKitBindingLicense $AccessKitBindingLicense `
        -WgpuLinkage Shared `
        -WgpuArtifact $SdkWgpuRuntime `
        -WgpuLicenseApache (Join-Path $WgpuLicenseRoot 'LICENSE-APACHE.txt') `
        -WgpuLicenseMIT (Join-Path $WgpuLicenseRoot 'LICENSE-MIT.txt') `
        -PrivateLibraryPaths @($SdkWgpuRuntime) `
        -SmokeTest
    Write-Host 'Default smoke regression passed: missing smokeArguments uses the bounded idle-validation argument.'

    $FakeSystemRoot = Join-Path $TestRoot 'synthetic-system'
    $FakeSystem32 = Join-Path $FakeSystemRoot 'System32'
    New-Item -ItemType Directory -Path $FakeSystem32 -Force | Out-Null
    [IO.File]::WriteAllBytes((Join-Path $FakeSystem32 'VCRUNTIME140.dll'), [byte[]]@(0x4d, 0x5a))
    $VCRuntimeExecutable = Join-Path $TestRoot 'imports-vcruntime.exe'
    New-TestPeWithImports $VCRuntimeExecutable @('VCRUNTIME140.dll', 'AlicornAuditMissing.dll')
    $RuntimeMetadataPath = Join-Path $TestRoot 'vcruntime-package.json'
    $RuntimeMetadata = Get-Content -LiteralPath (Join-Path $RepoRoot 'examples\01_hello\package.json') -Raw | ConvertFrom-Json
    $RuntimeMetadata.privateLibraries = @()
    $RuntimeMetadata | ConvertTo-Json -Depth 8 | Set-Content -LiteralPath $RuntimeMetadataPath -Encoding utf8

    $OriginalSystemRoot = $env:SystemRoot
    try {
        $env:SystemRoot = $FakeSystemRoot
        $Rejected = $false
        try {
            $RuntimeArguments = @{
                Executable = $VCRuntimeExecutable
                Metadata = $RuntimeMetadataPath
                SDLLinkage = 'Static'
                OutputDirectory = (Join-Path $TestRoot 'vcruntime-package')
                SDLLicense = $SDLLicense
            }
            & (Join-Path $PSScriptRoot 'package_app.ps1') @RuntimeArguments
        } catch {
            if ($_.Exception.Message -match "Unresolved non-system import 'VCRUNTIME140\.dll'") {
                $Rejected = $true
            } else {
                throw
            }
        }
        if (-not $Rejected) {
            throw 'The package auditor treated VCRUNTIME140.dll as OS-owned because it existed in synthetic System32.'
        }

        # Nothing links a library that the application loads while it runs.
        $LoadedLibrary = Join-Path $TestRoot 'loaded-at-run-time.dll'
        New-TestPeWithImports $LoadedLibrary @('VCRUNTIME140.dll')
        $LoadingExecutable = Join-Path $TestRoot 'loads-a-library.exe'
        New-TestPeWithImports $LoadingExecutable @('kernel32.dll')
        $LoadedArguments = $RuntimeArguments.Clone()
        $LoadedArguments.Executable = $LoadingExecutable
        $LoadedArguments.OutputDirectory = Join-Path $TestRoot 'loaded-library-package'
        $LoadedArguments.PrivateLibraryPaths = @($LoadedLibrary)
        $Rejected = $false
        try { & (Join-Path $PSScriptRoot 'package_app.ps1') @LoadedArguments } catch {
            if ($_.Exception.Message -notmatch "Unresolved non-system import 'VCRUNTIME140\.dll' required by 'loaded-at-run-time\.dll'") { throw }
            $Rejected = $true
        }
        if (-not $Rejected) {
            throw 'The package auditor did not read the imports of a private DLL that the executable does not link.'
        }

        $UIAutomationExecutable = Join-Path $TestRoot 'imports-uiautomationcore.exe'
        New-TestPeWithImports $UIAutomationExecutable @('uiautomationcore.dll')
        $UIAutomationMetadata = Get-Content -LiteralPath (Join-Path $RepoRoot 'examples\01_hello\package.json') -Raw | ConvertFrom-Json
        $UIAutomationMetadata.privateLibraries = @()
        $UIAutomationMetadataPath = Join-Path $TestRoot 'uiautomation-package.json'
        $UIAutomationMetadata | ConvertTo-Json -Depth 8 | Set-Content -LiteralPath $UIAutomationMetadataPath -Encoding utf8
        $UIAutomationOutput = Join-Path $TestRoot 'uiautomation-package'
        & (Join-Path $PSScriptRoot 'package_app.ps1') `
            -Executable $UIAutomationExecutable `
            -Metadata $UIAutomationMetadataPath `
            -SDLLinkage Static `
            -OutputDirectory $UIAutomationOutput `
            -SDLLicense $SDLLicense
        $UIAutomationManifest = Get-Content -LiteralPath (Join-Path $UIAutomationOutput 'alicorn-package.json') -Raw | ConvertFrom-Json
        if (@($UIAutomationManifest.dependencies.system) -notcontains 'uiautomationcore.dll') {
            throw 'The package manifest did not classify UIAutomationCore.dll as a Windows inbox dependency.'
        }

        $DeclaredRuntimeExecutable = Join-Path $TestRoot 'imports-declared-vcruntime.exe'
        New-TestPeWithImports $DeclaredRuntimeExecutable @('VCRUNTIME140.dll')
        $RuntimeMetadata.executableName = 'VCRuntimeDeclaredFixture'
        $RuntimeMetadata | Add-Member -NotePropertyName runtimePrerequisites -NotePropertyValue @('VCRUNTIME140.dll') -Force
        $RuntimeMetadataPath = Join-Path $TestRoot 'declared-vcruntime-package.json'
        $RuntimeMetadata | ConvertTo-Json -Depth 8 | Set-Content -LiteralPath $RuntimeMetadataPath -Encoding utf8
        $DeclaredRuntimeOutput = Join-Path $TestRoot 'declared-vcruntime-package'
        $DeclaredRuntimeArguments = @{
            Executable = $DeclaredRuntimeExecutable
            Metadata = $RuntimeMetadataPath
            SDLLinkage = 'Static'
            OutputDirectory = $DeclaredRuntimeOutput
            SDLLicense = $SDLLicense
        }
        & (Join-Path $PSScriptRoot 'package_app.ps1') @DeclaredRuntimeArguments
        $Manifest = Get-Content -LiteralPath (Join-Path $DeclaredRuntimeOutput 'alicorn-package.json') -Raw | ConvertFrom-Json
        if (@($Manifest.dependencies.runtimePrerequisites) -notcontains 'VCRUNTIME140.dll') {
            throw 'The package manifest omitted its explicitly declared VCRUNTIME140.dll prerequisite.'
        }
    } finally {
        if ($null -eq $OriginalSystemRoot) {
            Remove-Item Env:SystemRoot -ErrorAction SilentlyContinue
        } else {
            $env:SystemRoot = $OriginalSystemRoot
        }
    }
    Write-Host 'Negative audit regression passed: synthetic System32 presence does not classify VCRUNTIME140.dll as an OS dependency.'
} finally {
    if (Test-Path -LiteralPath $TestRoot) { Remove-Item -LiteralPath $TestRoot -Recurse -Force }
}
