function Initialize-AlicornMsvcEnvironment {
    if ($env:INCLUDE -and $env:LIB -and $env:VSCMD_VER) { return }

    $VsWhere = Join-Path ${env:ProgramFiles(x86)} 'Microsoft Visual Studio\Installer\vswhere.exe'
    if (-not (Test-Path -LiteralPath $VsWhere -PathType Leaf)) {
        if ($env:INCLUDE -and $env:LIB) { return }
        throw 'MSVC environment is not initialized and vswhere.exe was not found. Install the Visual C++ build tools or run from a Visual Studio Developer PowerShell.'
    }

    $Install = & $VsWhere -latest -products '*' -requires Microsoft.VisualStudio.Component.VC.Tools.x86.x64 -property installationPath
    if ($LASTEXITCODE -ne 0 -or -not $Install) {
        throw 'MSVC environment is not initialized and vswhere could not find Visual Studio with the x64 C++ toolchain.'
    }
    $VsDevCmd = Join-Path $Install 'Common7\Tools\VsDevCmd.bat'
    if (-not (Test-Path -LiteralPath $VsDevCmd -PathType Leaf)) {
        throw "MSVC environment setup script was not found: '$VsDevCmd'. Repair the Visual Studio C++ build tools installation."
    }

    $CommandShell = if ($env:ComSpec) { $env:ComSpec } else { 'cmd.exe' }
    $StartInfo = New-Object System.Diagnostics.ProcessStartInfo
    $StartInfo.FileName = $CommandShell
    $StartInfo.Arguments = "/d /c call `"$VsDevCmd`" -arch=x64 -host_arch=x64 >nul && set"
    $StartInfo.UseShellExecute = $false
    $StartInfo.CreateNoWindow = $true
    $StartInfo.RedirectStandardOutput = $true
    $StartInfo.RedirectStandardError = $true
    $Process = New-Object System.Diagnostics.Process
    $Process.StartInfo = $StartInfo
    try {
        if (-not $Process.Start()) { throw 'cmd.exe did not start.' }
        $OutputTask = $Process.StandardOutput.ReadToEndAsync()
        $ErrorTask = $Process.StandardError.ReadToEndAsync()
        $Process.WaitForExit()
        $EnvironmentOutput = $OutputTask.GetAwaiter().GetResult()
        $ErrorOutput = $ErrorTask.GetAwaiter().GetResult()
        if ($Process.ExitCode -ne 0) {
            throw "VsDevCmd.bat failed to initialize the x64 C++ environment (exit code $($Process.ExitCode)): $ErrorOutput"
        }
    }
    finally {
        $Process.Dispose()
    }
    $EnvironmentLines = $EnvironmentOutput -split "`r?`n"
    foreach ($Line in $EnvironmentLines) {
        $Separator = $Line.IndexOf('=')
        if ($Separator -le 0) { continue }
        $Name = $Line.Substring(0, $Separator)
        $Value = $Line.Substring($Separator + 1)
        [System.Environment]::SetEnvironmentVariable($Name, $Value, 'Process')
    }
    if (-not ($env:INCLUDE -and $env:LIB -and $env:VSCMD_VER)) {
        throw 'VsDevCmd.bat completed without exporting the expected INCLUDE, LIB, and VSCMD_VER variables.'
    }
}

# A compiler copied without its libraries, or a stale ODIN_ROOT, otherwise
# surfaces as an internal compiler error.
function Assert-AlicornOdinRoot {
    param([Parameter(Mandatory)][string]$Executable)

    $root = ''
    try { $root = (& $Executable root 2>&1 | Out-String).Trim() } catch { return }
    $problem = $null
    if ($root -and (Test-Path -LiteralPath $root -PathType Container)) {
        foreach ($directory in 'base', 'core', 'vendor') {
            if (-not (Test-Path -LiteralPath (Join-Path $root $directory) -PathType Container)) {
                $problem = "it has no $directory directory: $root"
                break
            }
        }
    } elseif ($root -like '*ODIN_ROOT*') {
        $problem = $root
    }
    if ($problem) {
        throw @"
The Odin installation for $Executable is incomplete;
$problem

Keep odin together with its base, core and vendor directories. If ODIN_ROOT is
set, unset it or point it at that installation.
"@
    }
}

function Resolve-AlicornOdin {
    param(
        [AllowNull()]
        [string]$Requested
    )

    $candidate = $Requested
    $source = '-Odin'
    if ([string]::IsNullOrWhiteSpace($candidate)) {
        $candidate = $env:ALICORN_ODIN
        $source = 'ALICORN_ODIN'
    }

    if ([string]::IsNullOrWhiteSpace($candidate)) {
        $candidate = 'odin'
        $source = 'PATH'
    }

    $hasPathSeparator = $candidate.Contains([IO.Path]::DirectorySeparatorChar) -or
        $candidate.Contains([IO.Path]::AltDirectorySeparatorChar)
    if ([IO.Path]::IsPathRooted($candidate) -or $hasPathSeparator) {
        if (-not (Test-Path -LiteralPath $candidate -PathType Leaf)) {
            throw "Odin executable not found at '$candidate' (from $source)."
        }

        $executable = (Resolve-Path -LiteralPath $candidate).Path
        Assert-AlicornOdinRoot -Executable $executable
        return $executable
    }

    $command = Get-Command -Name $candidate -CommandType Application -ErrorAction SilentlyContinue |
        Select-Object -First 1
    if ($command) {
        Assert-AlicornOdinRoot -Executable $command.Source
        return $command.Source
    }

    if ($source -eq 'PATH') {
        throw @"
Odin was not found.

Install Odin: https://odin-lang.org/docs/install/
Then add the Odin directory to PATH, or set ALICORN_ODIN to the compiler executable.
"@
    }

    throw "Odin executable '$candidate' was not found (from $source)."
}

function Get-GitHeadRevision {
    param([Parameter(Mandatory=$true)] [string]$Path)
    if (-not (Test-Path -LiteralPath (Join-Path $Path '.git'))) { return $null }
    if ($null -eq (Get-Command git -ErrorAction SilentlyContinue)) { return $null }
    $Revision = & git -C $Path rev-parse --verify HEAD
    if ($LASTEXITCODE -ne 0) { return $null }
    return ([string]$Revision).Trim()
}

function Get-AlicornCacheRoot {
    if ([string]::IsNullOrWhiteSpace($env:ALICORN_CACHE_DIR)) {
        return (Join-Path (Resolve-Path -LiteralPath (Join-Path $PSScriptRoot '..')).Path '.deps')
    }
    if (-not [IO.Path]::IsPathRooted($env:ALICORN_CACHE_DIR)) {
        throw "ALICORN_CACHE_DIR must be an absolute path: '$($env:ALICORN_CACHE_DIR)'."
    }
    return [IO.Path]::GetFullPath($env:ALICORN_CACHE_DIR).TrimEnd('\', '/')
}

function Get-AlicornAccessKitBinding {
    $ErrorActionPreference = 'Stop'
    $repoRoot = (Resolve-Path -LiteralPath (Join-Path $PSScriptRoot '..')).Path
    $pin = Get-Content -LiteralPath (Join-Path $repoRoot 'dependencies\odin-accesskit.json') -Raw | ConvertFrom-Json
    if ($pin.commit -cnotmatch '^[0-9a-f]{40}$') {
        throw 'dependencies/odin-accesskit.json must pin a full standalone commit SHA; PENDING_STANDALONE_SHA cannot be built.'
    }
    if ([string]::IsNullOrWhiteSpace($pin.repository)) { throw 'Missing odin-accesskit repository in dependency pin.' }
    $checkout = Join-Path (Get-AlicornCacheRoot) 'odin-accesskit'
    if (-not [string]::IsNullOrWhiteSpace($env:ALICORN_CACHE_DIR)) { $checkout = Join-Path $checkout $pin.commit }
    New-Item -ItemType Directory -Path (Split-Path -Parent $checkout) -Force | Out-Null
    $lockPath = "$checkout.checkout.lock"
    $lock = $null
    $deadline = [DateTime]::UtcNow.AddMinutes(10)
    while (-not $lock) {
        try { $lock = [IO.File]::Open($lockPath, [IO.FileMode]::OpenOrCreate, [IO.FileAccess]::ReadWrite, [IO.FileShare]::None) }
        catch [IO.IOException] {
            if ([DateTime]::UtcNow -ge $deadline) { throw "Timed out waiting for the binding checkout lock: '$lockPath'." }
            Start-Sleep -Milliseconds 250
        }
    }
    try {
        if (-not (Test-Path -LiteralPath (Join-Path $checkout '.git') -PathType Container)) {
            if ((Test-Path -LiteralPath $checkout) -and @(Get-ChildItem -LiteralPath $checkout -Force).Count) {
                throw "Refusing to initialize a nonempty binding checkout: '$checkout'."
            }
            & git init --quiet $checkout
            if ($LASTEXITCODE -ne 0) { throw 'Could not initialize the standalone binding checkout.' }
            & git -C $checkout remote add origin $pin.repository
            if ($LASTEXITCODE -ne 0) { throw 'Could not set the standalone binding remote.' }
        }
        $remote = & git -C $checkout remote get-url origin
        if ($LASTEXITCODE -ne 0 -or $remote -cne $pin.repository) { throw "Binding checkout origin does not match the pin: '$checkout'." }
        $changes = & git -C $checkout status --porcelain --untracked-files=normal
        if ($LASTEXITCODE -ne 0 -or $changes) { throw "Binding checkout must be clean: '$checkout'." }
        $head = & git -C $checkout rev-parse --verify --quiet HEAD
        if ($LASTEXITCODE -ne 0 -or $head -cne $pin.commit) {
            & git -C $checkout fetch --quiet --depth 1 origin $pin.commit
            if ($LASTEXITCODE -ne 0) { throw "Could not fetch pinned odin-accesskit commit '$($pin.commit)'." }
            & git -C $checkout -c advice.detachedHead=false checkout --quiet --detach $pin.commit
            if ($LASTEXITCODE -ne 0) { throw 'Could not check out the pinned standalone binding.' }
        }
        $head = & git -C $checkout rev-parse --verify HEAD
        if ($LASTEXITCODE -ne 0 -or $head -cne $pin.commit) { throw 'Standalone binding HEAD does not match the pin.' }
        return [pscustomobject]@{ Root = $checkout; Repository = $pin.repository; Commit = $pin.commit }
    } finally { $lock.Dispose() }
}

function Get-AlicornWgpuNativePlatform {
    param([string]$Platform)
    if ($Platform) {
        if ($Platform -in @('windows-x86_64', 'linux-x86_64-gnu', 'macos-aarch64')) { return $Platform }
        throw "Unsupported wgpu-native platform key '$Platform'. Expected windows-x86_64, linux-x86_64-gnu or macos-aarch64."
    }
    if ($env:OS -eq 'Windows_NT') { return 'windows-x86_64' }
    throw 'The PowerShell wgpu-native bootstrap supports Windows x86_64; use tools/wgpu_native.sh on macOS and Linux.'
}

function Get-AlicornWgpuNativeManifestPath {
    $override = $env:ALICORN_WGPU_NATIVE_MANIFEST
    if (-not [string]::IsNullOrWhiteSpace($override)) {
        if (-not [IO.Path]::IsPathRooted($override)) {
            throw "ALICORN_WGPU_NATIVE_MANIFEST must be an absolute path: '$override'."
        }
        if (-not (Test-Path -LiteralPath $override -PathType Leaf)) {
            throw "ALICORN_WGPU_NATIVE_MANIFEST does not exist: '$override'."
        }
        return (Resolve-Path -LiteralPath $override).Path
    }
    $repoRoot = (Resolve-Path -LiteralPath (Join-Path $PSScriptRoot '..')).Path
    $manifest = Join-Path $repoRoot 'dependencies\wgpu-native-dist.json'
    if (-not (Test-Path -LiteralPath $manifest -PathType Leaf)) { throw "wgpu-native distribution manifest is missing: '$manifest'." }
    return $manifest
}

function Assert-AlicornWgpuPin {
    param([string]$Value, [string]$Label)
    if ($Value -cnotmatch '^[0-9a-fA-F]{64}$') { throw "$Label must be a 64-digit SHA-256 pin; got '$Value'." }
    if ($Value -cnotmatch '^[0-9a-f]{64}$') {
        # The manifest pins lowercase hashes; reject uppercase edits rather than
        # silently accepting a different pin representation.
        if ($Value -cne $Value.ToLowerInvariant()) { throw "$Label must use lowercase hexadecimal in dependencies/wgpu-native-dist.json." }
    }
    return $Value.ToLowerInvariant()
}

function Test-AlicornWgpuCapabilities {
    param($Capabilities, [string[]]$Required)
    foreach ($Capability in @($Required)) {
        $Property = $null
        if ($null -ne $Capabilities) { $Property = $Capabilities.PSObject.Properties[$Capability] }
        if ($null -eq $Property -or $Property.Value -ne $true) { return $false }
    }
    return $true
}

# Deterministic supplier selection from the checked-in pin manifest. No GitHub
# API or release listing is consulted: the manifest alone names the supplier,
# version, URL and hashes.
function Get-AlicornWgpuNativeSelection {
    param(
        [string]$Platform,
        [string]$ManifestPath
    )
    if (-not $Platform) { $Platform = Get-AlicornWgpuNativePlatform }
    if (-not $ManifestPath) { $ManifestPath = Get-AlicornWgpuNativeManifestPath }
    $manifest = Get-Content -LiteralPath $ManifestPath -Raw | ConvertFrom-Json
    if ($manifest.schemaVersion -ne 1) { throw "Unsupported wgpu-native manifest schemaVersion '$($manifest.schemaVersion)'." }
    if ($manifest.resolution.preference -ne 'official-when-capable') {
        throw "Unsupported wgpu-native resolution preference '$($manifest.resolution.preference)'."
    }
    $required = @($manifest.resolution.requiredCapabilities)
    if ($required.Count -eq 0) { throw 'wgpu-native manifest lists no requiredCapabilities.' }
    $officialCapable = Test-AlicornWgpuCapabilities -Capabilities $manifest.official.capabilities -Required $required
    $supplier = $null
    $variant = 'official'
    $entry = $null
    if ($officialCapable) {
        $supplier = 'official'
        $entry = $manifest.official.platforms.PSObject.Properties[$Platform]
        if ($null -eq $entry) { throw "Official wgpu-native release is marked capable but pins no $Platform asset." }
        $entry = $entry.Value
    } else {
        $supplier = 'alicorn-overlay'
        $variant = [string]$manifest.resolution.preferredVariant
        if ([string]::IsNullOrWhiteSpace($variant)) { throw 'wgpu-native manifest does not name a preferredVariant.' }
        $variantProperty = $manifest.variants.PSObject.Properties[$variant]
        if ($null -eq $variantProperty) { throw "wgpu-native manifest has no variant '$variant'." }
        $variantEntry = $variantProperty.Value
        if (-not (Test-AlicornWgpuCapabilities -Capabilities $variantEntry.capabilities -Required $required)) {
            throw "wgpu-native variant '$variant' does not provide the required capabilities: $($required -join ', ')."
        }
        $platformProperty = $variantEntry.platforms.PSObject.Properties[$Platform]
        if ($null -eq $platformProperty) { throw "wgpu-native variant '$variant' has no platform '$Platform'." }
        $entry = $platformProperty.Value
        if ($entry.status -ne 'published' -or [string]::IsNullOrWhiteSpace([string]$entry.archiveSha256) -or [string]::IsNullOrWhiteSpace([string]$entry.binarySha256)) {
            throw "wgpu-native overlay variant '$variant' for $Platform is pending independent verification in ${ManifestPath}. A published release asset and pinned SHA-256 pins are required; no dynamic upstream lookup is permitted."
        }
    }
    if ($entry.status -ne 'published') { throw "Selected wgpu-native platform '$Platform' is not published in ${ManifestPath}." }
    $archiveSha = Assert-AlicornWgpuPin -Value ([string]$entry.archiveSha256) -Label 'archiveSha256'
    $binarySha = Assert-AlicornWgpuPin -Value ([string]$entry.binarySha256) -Label 'binarySha256'
    if ([string]::IsNullOrWhiteSpace([string]$entry.url)) { throw "Selected wgpu-native platform '$Platform' has no archive URL." }
    if ([string]::IsNullOrWhiteSpace([string]$entry.binary)) { throw "Selected wgpu-native platform '$Platform' has no binary path." }
    $patches = @()
    foreach ($patch in @($entry.patches)) {
        if ($null -eq $patch) { continue }
        $patches += [pscustomobject]@{ file = [string]$patch.file; sha256 = Assert-AlicornWgpuPin -Value ([string]$patch.sha256) -Label "patch $($patch.file)" }
    }
    $licenses = @()
    foreach ($license in @($entry.licenses)) { if ($license) { $licenses += [string]$license } }
    return [pscustomobject]@{
        Supplier = $supplier
        Variant = $variant
        Release = $(if ($supplier -eq 'official') { [string]$manifest.official.tag } else { [string]$manifest.release })
        UpstreamTag = [string]$manifest.upstream.tag
        SourceRevision = [string]$entry.sourceRevision
        Url = [string]$entry.url
        ArchiveSha256 = $archiveSha
        BinaryRelative = ([string]$entry.binary).Replace('/' , '\')
        BinarySha256 = $binarySha
        Patches = $patches
        Licenses = $licenses
        Toolchain = $entry.toolchain
        ManifestPath = $ManifestPath
        Platform = $Platform
        OfficialNoticeSource = $(if ($manifest.official.noticeSource) { [string]$manifest.official.noticeSource } else { $null })
    }
}

function Get-AlicornWgpuNativeVendorRelativePath {
    param([string]$Platform)
    switch ($Platform) {
        'windows-x86_64' { return 'vendor\wgpu\lib\wgpu-windows-x86_64-msvc-release' }
        'linux-x86_64-gnu' { return 'vendor\wgpu\lib\wgpu-linux-x86_64-release' }
        'macos-aarch64' { return 'vendor\wgpu\lib\wgpu-macos-aarch64-release' }
        default { throw "Unsupported wgpu-native platform '$Platform'." }
    }
}

function Get-AlicornWgpuNoticeName {
    param([string]$RelativeLicensePath)
    $leaf = Split-Path -Leaf $RelativeLicensePath
    switch -CaseSensitive ($leaf) {
        'LICENSE-APACHE.txt' { return 'wgpu-native-LICENSE-APACHE.txt' }
        'LICENSE-MIT.txt' { return 'wgpu-native-LICENSE-MIT.txt' }
        'THIRD-PARTY-NOTICES.md' { return 'wgpu-native-THIRD-PARTY-NOTICES.md' }
        'notices.json' { return 'wgpu-native-notices.json' }
        default { return ('wgpu-native-' + $leaf) }
    }
}

function Get-AlicornWgpuNativeProvenance {
    param([Parameter(Mandatory)]$Resolution)
    $patches = @(foreach ($patch in @($Resolution.Patches)) {
            [ordered]@{ file = $patch.file; sha256 = $patch.sha256 }
        })
    $archiveUrl = if ($null -ne $Resolution.PSObject.Properties['ArchiveUrl']) { $Resolution.ArchiveUrl } else { $Resolution.Url }
    return [ordered]@{
        supplier = $Resolution.Supplier
        variant = $Resolution.Variant
        release = $Resolution.Release
        upstreamTag = $Resolution.UpstreamTag
        sourceRevision = $Resolution.SourceRevision
        patches = $patches
        binary = $Resolution.BinaryRelative.Replace('\', '/')
        binarySha256 = $Resolution.BinarySha256
        archive = [ordered]@{ url = $archiveUrl; sha256 = $Resolution.ArchiveSha256 }
        licenses = @($Resolution.Licenses)
    }
}

function Test-AlicornFileSha256 {
    param([string]$Path, [string]$Expected)
    if (-not (Test-Path -LiteralPath $Path -PathType Leaf)) { return $false }
    $Actual = (Get-FileHash -LiteralPath $Path -Algorithm SHA256).Hash.ToLowerInvariant()
    return $Actual -ceq $Expected.ToLowerInvariant()
}

function Find-AlicornPackageRoot {
    param([string]$ExtractRoot, [string]$BinaryRelative)
    $binaryNormalized = $BinaryRelative.Replace('\', '/').TrimStart('/')
    $candidates = @($ExtractRoot)
    $direct = Join-Path $ExtractRoot $BinaryRelative
    if (Test-Path -LiteralPath $direct -PathType Leaf) { return (Resolve-Path -LiteralPath $ExtractRoot).Path }
    $matches = @()
    foreach ($File in Get-ChildItem -LiteralPath $ExtractRoot -Recurse -File -ErrorAction SilentlyContinue) {
        $full = $File.FullName.Replace('\', '/')
        if ($full.EndsWith('/' + $binaryNormalized, [StringComparison]::OrdinalIgnoreCase)) {
            $root = $File.FullName
            foreach ($segment in $binaryNormalized.Split('/')) { $root = Split-Path -Parent $root }
            $matches += $root
        }
    }
    $matches = @($matches | Select-Object -Unique)
    if ($matches.Count -ne 1) { throw "Archive does not contain exactly one package root with '$BinaryRelative' (found $($matches.Count))." }
    return (Resolve-Path -LiteralPath $matches[0]).Path
}

function Resolve-AlicornWgpuNative {
    param(
        [string]$Odin,
        [string]$OdinRoot,
        [string]$Platform,
        [string]$ManifestPath
    )
    $Selection = Get-AlicornWgpuNativeSelection -Platform $Platform -ManifestPath $ManifestPath
    if (-not $OdinRoot) {
        if (-not $Odin) { throw 'Resolve-AlicornWgpuNative needs -Odin or -OdinRoot.' }
        $OdinRoot = (& $Odin root | Out-String).Trim()
        if ($LASTEXITCODE -ne 0 -or [string]::IsNullOrWhiteSpace($OdinRoot)) { throw "Could not resolve the Odin root from '$Odin'." }
    }
    $OdinRoot = [IO.Path]::GetFullPath($OdinRoot).TrimEnd('\', '/')
    if (-not (Test-Path -LiteralPath (Join-Path $OdinRoot 'vendor\wgpu\wgpu.odin') -PathType Leaf)) {
        throw "Odin vendor:wgpu package not found under '$OdinRoot'."
    }
    $destination = Join-Path $OdinRoot (Get-AlicornWgpuNativeVendorRelativePath -Platform $Selection.Platform)
    $destinationBinary = Join-Path $destination $Selection.BinaryRelative
    $sidecarPath = Join-Path $destination 'alicorn-resolution.json'

    $returnObject = {
        param($PackageRoot, $BinaryPath)
        return [pscustomobject]@{
            Supplier = $Selection.Supplier
            Variant = $Selection.Variant
            Release = $Selection.Release
            UpstreamTag = $Selection.UpstreamTag
            SourceRevision = $Selection.SourceRevision
            Patches = $Selection.Patches
            ArchiveUrl = $Selection.Url
            ArchiveSha256 = $Selection.ArchiveSha256
            BinaryRelative = $Selection.BinaryRelative.Replace('\', '/')
            BinarySha256 = $Selection.BinarySha256
            BinaryPath = $BinaryPath
            PackageRoot = $PackageRoot
            LicenseDirectory = (Join-Path $PackageRoot 'licenses')
            SidecarPath = $sidecarPath
            Licenses = $Selection.Licenses
            ManifestPath = $Selection.ManifestPath
            Platform = $Selection.Platform
        }
    }

    if (Test-AlicornFileSha256 -Path $destinationBinary -Expected $Selection.BinarySha256) {
        foreach ($license in @($Selection.Licenses)) {
            $licensePath = Join-Path $destination ($license.Replace('/', '\'))
            if (-not (Test-Path -LiteralPath $licensePath -PathType Leaf)) {
                throw "Installed wgpu-native package at '$destination' is missing pinned notice '$license'."
            }
        }
        $existing = & $returnObject $destination $destinationBinary
        $existingProvenance = Get-AlicornWgpuNativeProvenance -Resolution $existing
        $existingSidecar = [ordered]@{
            schemaVersion = 1
            supplier = $existingProvenance.supplier
            variant = $existingProvenance.variant
            release = $existingProvenance.release
            upstreamTag = $existingProvenance.upstreamTag
            sourceRevision = $existingProvenance.sourceRevision
            patches = $existingProvenance.patches
            archive = $existingProvenance.archive
            binary = [ordered]@{ path = $existingProvenance.binary; sha256 = $existingProvenance.binarySha256 }
            licenseDirectory = 'licenses'
            licenses = @($Selection.Licenses)
        }
        try { $existingSidecar | ConvertTo-Json -Depth 8 | Set-Content -LiteralPath $sidecarPath -Encoding utf8 } catch { }
        return $existing
    }

    $cacheKeyLabel = if ($Selection.Supplier -eq 'official') { 'official-' + $Selection.UpstreamTag } else { 'overlay-' + $Selection.Variant }
    $cacheEntry = Join-Path (Join-Path (Join-Path (Get-AlicornCacheRoot) 'wgpu-native') $cacheKeyLabel) (Join-Path $Selection.Platform $Selection.ArchiveSha256)
    $archivePath = Join-Path $cacheEntry 'archive.zip'
    $packagePath = Join-Path $cacheEntry 'package'
    $offline = $env:ALICORN_OFFLINE -eq '1'
    $repoRoot = (Resolve-Path -LiteralPath (Join-Path $PSScriptRoot '..')).Path

    if (-not (Test-AlicornFileSha256 -Path $archivePath -Expected $Selection.ArchiveSha256)) {
        if (Test-Path -LiteralPath $archivePath -PathType Leaf) {
            if ($offline) { throw "Cached wgpu-native archive failed its pinned SHA-256 check while offline: '$archivePath'." }
            Remove-Item -LiteralPath $archivePath -Force
        }
        New-Item -ItemType Directory -Force -Path $cacheEntry | Out-Null
        $tempArchive = $archivePath + '.download-' + [guid]::NewGuid().ToString('N')
        try {
            if ($Selection.Url -match '^file://') {
                $local = ([Uri]$Selection.Url).LocalPath
                if (-not (Test-Path -LiteralPath $local -PathType Leaf)) { throw "Local wgpu-native archive not found: '$local'." }
                Copy-Item -LiteralPath $local -Destination $tempArchive -Force
            } elseif ($Selection.Url -match '^[A-Za-z]:[\\/]' -or $Selection.Url.StartsWith('\\')) {
                if (-not (Test-Path -LiteralPath $Selection.Url -PathType Leaf)) { throw "Local wgpu-native archive not found: '$($Selection.Url)'." }
                Copy-Item -LiteralPath $Selection.Url -Destination $tempArchive -Force
            } else {
                if ($offline) {
                    throw "wgpu-native archive is not cached and ALICORN_OFFLINE=1 forbids network access: $($Selection.Url). Populate `.deps/wgpu-native` (or ALICORN_CACHE_DIR) from a previous online run. See docs/consumer.md for the offline contract."
                }
                if ($Selection.Url -notmatch '^https://') { throw "Unsupported wgpu-native archive URL '$($Selection.Url)'; expected https:// or a local file path." }
                try { [Net.ServicePointManager]::SecurityProtocol = [Net.ServicePointManager]::SecurityProtocol -bor [Net.SecurityProtocolType]::Tls12 } catch { }
                Invoke-WebRequest -Uri $Selection.Url -OutFile $tempArchive -UseBasicParsing
            }
            if (-not (Test-AlicornFileSha256 -Path $tempArchive -Expected $Selection.ArchiveSha256)) {
                $actual = if (Test-Path -LiteralPath $tempArchive) { (Get-FileHash -LiteralPath $tempArchive -Algorithm SHA256).Hash.ToLowerInvariant() } else { 'missing' }
                throw "wgpu-native archive SHA-256 mismatch for '$($Selection.Url)'. Expected $($Selection.ArchiveSha256); got $actual."
            }
            Move-Item -LiteralPath $tempArchive -Destination $archivePath -Force
        } finally {
            if (Test-Path -LiteralPath $tempArchive) { Remove-Item -LiteralPath $tempArchive -Force -ErrorAction SilentlyContinue }
        }
    }

    $cachedBinary = Join-Path $packagePath $Selection.BinaryRelative
    if (-not (Test-AlicornFileSha256 -Path $cachedBinary -Expected $Selection.BinarySha256)) {
        if (Test-Path -LiteralPath $packagePath) { Remove-Item -LiteralPath $packagePath -Recurse -Force }
        $extractRoot = Join-Path $cacheEntry ('extract-' + [guid]::NewGuid().ToString('N'))
        try {
            New-Item -ItemType Directory -Force -Path $extractRoot | Out-Null
            Expand-Archive -LiteralPath $archivePath -DestinationPath $extractRoot -Force
            $packageRoot = Find-AlicornPackageRoot -ExtractRoot $extractRoot -BinaryRelative $Selection.BinaryRelative
            $extractedBinary = Join-Path $packageRoot $Selection.BinaryRelative
            if (-not (Test-AlicornFileSha256 -Path $extractedBinary -Expected $Selection.BinarySha256)) {
                $actual = if (Test-Path -LiteralPath $extractedBinary) { (Get-FileHash -LiteralPath $extractedBinary -Algorithm SHA256).Hash.ToLowerInvariant() } else { 'missing' }
                throw "wgpu-native binary SHA-256 mismatch after extraction. Expected $($Selection.BinarySha256); got $actual."
            }
            if ($Selection.Supplier -eq 'official') {
                $noticeSource = Join-Path $repoRoot $Selection.OfficialNoticeSource
                foreach ($license in @($Selection.Licenses)) {
                    $target = Join-Path $packageRoot ($license.Replace('/', '\'))
                    if (-not (Test-Path -LiteralPath $target -PathType Leaf)) {
                        $source = Join-Path $noticeSource (Split-Path -Leaf $license)
                        if (-not (Test-Path -LiteralPath $source -PathType Leaf)) { throw "Official wgpu-native notice '$license' is missing from both the archive and '$noticeSource'." }
                        New-Item -ItemType Directory -Force -Path (Split-Path -Parent $target) | Out-Null
                        Copy-Item -LiteralPath $source -Destination $target -Force
                    }
                }
            }
            foreach ($license in @($Selection.Licenses)) {
                $target = Join-Path $packageRoot ($license.Replace('/', '\'))
                if (-not (Test-Path -LiteralPath $target -PathType Leaf) -or (Get-Item -LiteralPath $target).Length -le 0) {
                    throw "wgpu-native package is missing required notice '$license'."
                }
            }
            Move-Item -LiteralPath $packageRoot -Destination $packagePath
        } finally {
            if (Test-Path -LiteralPath $extractRoot) { Remove-Item -LiteralPath $extractRoot -Recurse -Force -ErrorAction SilentlyContinue }
        }
    }

    $parent = Split-Path -Parent $destination
    New-Item -ItemType Directory -Force -Path $parent | Out-Null
    $stage = $destination + '.alicorn-install-' + [guid]::NewGuid().ToString('N')
    New-Item -ItemType Directory -Force -Path $stage | Out-Null
    $backup = $null
    try {
        Get-ChildItem -LiteralPath $packagePath -Force | ForEach-Object {
            Copy-Item -LiteralPath $_.FullName -Destination $stage -Recurse -Force
        }
        $installed = & $returnObject $destination $destinationBinary
        $provenance = Get-AlicornWgpuNativeProvenance -Resolution $installed
        $sidecar = [ordered]@{
            schemaVersion = 1
            supplier = $provenance.supplier
            variant = $provenance.variant
            release = $provenance.release
            upstreamTag = $provenance.upstreamTag
            sourceRevision = $provenance.sourceRevision
            patches = $provenance.patches
            archive = $provenance.archive
            binary = [ordered]@{ path = $provenance.binary; sha256 = $provenance.binarySha256 }
            licenseDirectory = 'licenses'
            licenses = @($Selection.Licenses)
        }
        $sidecar | ConvertTo-Json -Depth 8 | Set-Content -LiteralPath (Join-Path $stage 'alicorn-resolution.json') -Encoding utf8
        if (Test-Path -LiteralPath $destination) {
            $backup = $destination + '.alicorn-backup-' + [guid]::NewGuid().ToString('N')
            Move-Item -LiteralPath $destination -Destination $backup
        }
        try {
            Move-Item -LiteralPath $stage -Destination $destination
        } catch {
            if ($backup -and (Test-Path -LiteralPath $backup)) { Move-Item -LiteralPath $backup -Destination $destination }
            throw
        }
        if ($backup -and (Test-Path -LiteralPath $backup)) { Remove-Item -LiteralPath $backup -Recurse -Force -ErrorAction SilentlyContinue }
    } finally {
        if (Test-Path -LiteralPath $stage) { Remove-Item -LiteralPath $stage -Recurse -Force -ErrorAction SilentlyContinue }
    }
    if (-not (Test-AlicornFileSha256 -Path $destinationBinary -Expected $Selection.BinarySha256)) {
        throw "Installed wgpu-native binary failed its pinned SHA-256 check at '$destinationBinary'."
    }
    return (& $returnObject $destination $destinationBinary)
}

# Static (the default) links AccessKit into the executable. Shared links the
# DLL import library; RuntimeLibrary is the accesskit.dll to ship beside the
# executable, and CompilerArguments carry -define:ACCESSKIT_SHARED=true.
function Get-AlicornAccessKit {
    param([ValidateSet('Static', 'Shared')][string]$Linkage = 'Static')
    $ErrorActionPreference = 'Stop'
    $binding = Get-AlicornAccessKitBinding
    $native = & (Join-Path $binding.Root 'tools\bootstrap.ps1') -CacheRoot (Join-Path (Get-AlicornCacheRoot) 'accesskit') -Linkage $Linkage
    if (-not $native -or -not $native.Root -or -not $native.Archive -or -not $native.Library -or
        -not $native.LibraryDirectory -or -not $native.CompilerArguments) {
        throw 'Standalone AccessKit bootstrap must return Root, Archive, Library, LibraryDirectory, LinkerFlags, and CompilerArguments.'
    }
    if ($Linkage -eq 'Shared' -and ($native.Linkage -ne 'Shared' -or -not $native.RuntimeLibrary)) {
        throw 'Standalone AccessKit bootstrap did not return a shared RuntimeLibrary; update dependencies/odin-accesskit.json.'
    }
    $native | Add-Member -NotePropertyName BindingRoot -NotePropertyValue $binding.Root
    $native | Add-Member -NotePropertyName BindingRepository -NotePropertyValue $binding.Repository
    $native | Add-Member -NotePropertyName BindingCommit -NotePropertyValue $binding.Commit
    $native.CompilerArguments = @("-collection:accesskit=$($binding.Root)") + @($native.CompilerArguments)
    return $native
}

# Native ui.run and testui/capture default to the shared SDL3/WebGPU host.
# -define:ALICORN_RENDERER=sdl_gpu (or -Renderer SDL_GPU in the build helpers)
# selects the reference SDL_GPU host explicitly.
function Get-AlicornRendererName {
    param(
        [string[]]$Arguments = @(),
        [string]$Renderer = ''
    )
    $Value = $Renderer
    if ([string]::IsNullOrWhiteSpace($Value)) {
        $Definitions = @($Arguments | Where-Object { $_ -match '(?i)^-define:ALICORN_RENDERER=' })
        if ($Definitions.Count -gt 0) {
            $Value = ($Definitions[-1] -replace '^(?i)-define:ALICORN_RENDERER=', '').Trim().Trim('"')
        }
    }
    if ([string]::IsNullOrWhiteSpace($Value)) { $Value = 'webgpu' }
    if ($Value -match '(?i)^(webgpu|web-gpu|gpu)$') { return 'WebGPU' }
    if ($Value -match '(?i)^(sdl[_-]?gpu|sdlgpu|native)$') { return 'SDL_GPU' }
    throw "Unknown Alicorn renderer '$Value'. Use WebGPU (default) or SDL_GPU (explicit development override)."
}

# A package manager's shim is not beside Odin's libraries, so ask the compiler.
function Get-AlicornOdinRoot {
    param([Parameter(Mandatory)][string]$Odin)
    $Root = (& $Odin root | Out-String).Trim()
    if ($LASTEXITCODE -ne 0 -or [string]::IsNullOrWhiteSpace($Root)) { throw "Could not resolve the Odin root from '$Odin'." }
    return [IO.Path]::GetFullPath($Root).TrimEnd('\', '/')
}

function Assert-AlicornSdlRuntime {
    param(
        [Parameter(Mandatory)][string]$Odin
    )
    $OdinRoot = Get-AlicornOdinRoot -Odin $Odin
    $SDL3 = Join-Path $OdinRoot 'vendor\sdl3\SDL3.dll'
    if (-not (Test-Path -LiteralPath $SDL3 -PathType Leaf)) {
        throw "SDL3.dll not found at '$SDL3'. Use an Odin distribution that includes vendor/sdl3."
    }
    if ((Get-Item -LiteralPath $SDL3).Length -lt 100000) {
        throw "SDL3.dll at '$SDL3' appears to be a Git LFS pointer. Run 'git lfs pull' in the Odin checkout."
    }
    return $SDL3
}

function Stage-AlicornSdlRuntime {
    param(
        [Parameter(Mandatory)][string]$Odin,
        [Parameter(Mandatory)][string]$Executable
    )
    $SDL3 = Assert-AlicornSdlRuntime -Odin $Odin
    $ExecutableDirectory = Split-Path -Parent $Executable
    New-Item -ItemType Directory -Force -Path $ExecutableDirectory | Out-Null
    Copy-Item -LiteralPath $SDL3 -Destination (Join-Path $ExecutableDirectory 'SDL3.dll') -Force
}

function Test-AlicornWgpuShared {
    param(
        [string[]]$Arguments = @(),
        [switch]$WebGPU,
        [string]$Renderer = ''
    )
    $Definitions = @($Arguments | Where-Object { $_ -match '(?i)^-define:WGPU_SHARED=(true|false)$' })
    if ($Definitions.Count -gt 0) { return $Definitions[-1] -match '(?i)=true$' }
    if ($WebGPU) { return $true }
    $Selected = Get-AlicornRendererName -Arguments $Arguments -Renderer $Renderer
    return $Selected -eq 'WebGPU'
}

function Assert-AlicornWgpuRuntime {
    param([Parameter(Mandatory)][string]$Odin)
    $Resolution = Resolve-AlicornWgpuNative -Odin $Odin
    if (-not (Test-Path -LiteralPath $Resolution.BinaryPath -PathType Leaf) -or (Get-Item -LiteralPath $Resolution.BinaryPath).Length -lt 100000) {
        throw "Shared wgpu-native DLL not resolved from the pinned manifest at '$($Resolution.BinaryPath)'."
    }
    return $Resolution.BinaryPath
}

function Stage-AlicornWgpuRuntime {
    param(
        [Parameter(Mandatory)][string]$Odin,
        [Parameter(Mandatory)][string]$Executable
    )
    $Resolution = Resolve-AlicornWgpuNative -Odin $Odin
    $Wgpu = $Resolution.BinaryPath
    $ExecutableDirectory = Split-Path -Parent $Executable
    New-Item -ItemType Directory -Force -Path $ExecutableDirectory | Out-Null
    Copy-Item -LiteralPath $Wgpu -Destination (Join-Path $ExecutableDirectory 'wgpu_native.dll') -Force
}

function Get-AlicornRendererArguments {
    param(
        [string[]]$Arguments = @(),
        [switch]$WebGPU,
        [string]$Renderer = ''
    )
    $Result = @($Arguments)
    if (-not [string]::IsNullOrWhiteSpace($Renderer)) {
        $HasRendererDefine = @($Result | Where-Object { $_ -match '(?i)^-define:ALICORN_RENDERER=' }).Count -gt 0
        if (-not $HasRendererDefine) {
            $Selected = Get-AlicornRendererName -Renderer $Renderer
            if ($Selected -eq 'SDL_GPU') {
                $Result += '-define:ALICORN_RENDERER=sdl_gpu'
            }
        }
    }
    $IsWasmTarget = @($Result | Where-Object { $_ -match '^-target:(js_wasm|wasm)' }).Count -gt 0
    $EffectiveRenderer = if ($WebGPU) { 'WebGPU' } else { Get-AlicornRendererName -Arguments $Result }
    $HasWgpuShared = @($Result | Where-Object { $_ -ilike '-define:WGPU_SHARED=*' }).Count -gt 0
    if ($EffectiveRenderer -eq 'WebGPU' -and -not $HasWgpuShared -and -not $IsWasmTarget) {
        # AccessKit's Rust static library and Odin's static wgpu-native both
        # define rust_eh_personality. The default WebGPU build uses the shared
        # wgpu-native runtime on every desktop platform.
        $Result += '-define:WGPU_SHARED=true'
    }
    return ,$Result
}
