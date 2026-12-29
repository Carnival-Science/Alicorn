param(
    [string]$OutputDir = 'out\wgpu-native-dist\package',
    [switch]$MemoryHints,
    [switch]$Reproducible,
    [string]$Target = 'x86_64-pc-windows-msvc',
    [string]$LlvmDir = ''
)

# Build Alicorn's wgpu-native distribution from pinned upstream source.
#
# Upstream v29.0.1.1 (6aed50955d934ac36049ba8d002034841633ae02) plus:
#   - upstream PR #650 commit f80985b (src/lib.rs at f5a76d8)
#   - optionally upstream PR #619 memory hints (-MemoryHints)
#
# Output is a checksummed, license-complete package ready for GitHub Releases
# and for the installation contract (docs/research/issue-292-wgpu-distribution-2026-12-29.md).
# Requires: git, rustup with the pinned toolchain, Visual Studio C++ build tools,
# libclang (LLVM 23.1.5 recommended; set LIBCLANG_PATH or -LlvmDir), Python 3.

$ErrorActionPreference = 'Stop'
Set-StrictMode -Version Latest

$Root = Split-Path -Parent $PSScriptRoot
$DistRoot = Join-Path $Root 'out\wgpu-native-dist'
$Source = Join-Path $DistRoot 'src'
$OutputPath = if ([System.IO.Path]::IsPathRooted($OutputDir)) { $OutputDir } else { Join-Path $Root $OutputDir }

$UpstreamRepository = 'https://github.com/gfx-rs/wgpu-native.git'
$UpstreamTag = 'v29.0.1.1'
$UpstreamCommit = '6aed50955d934ac36049ba8d002034841633ae02'
$PatchDirectory = Join-Path $Root 'dependencies\patches'
$Patch650Name = 'wgpu-native-v29.0.1.1-upstream-650.patch'
$Patch650Sha = 'F35A15407FB7CBE8AA405E536DAE3AE1EFE7C0411BC51DEF742BEB76BDF18CA2'
$PatchHintsName = 'wgpu-native-v29.0.1.1-memory-hints.patch'
$PatchHintsSha = 'EE666A1AA04BFC32D9D640A1ECFD95DC06546686DF8117F6F78289E4A88EE5F7'

function Get-OptionalCommand([string]$Name) {
    $Command = Get-Command $Name -ErrorAction SilentlyContinue | Select-Object -First 1
    if (-not $Command) { throw "Required command '$Name' was not found on PATH." }
    return $Command.Source
}

# Native commands write progress and warnings to stderr. Windows PowerShell 5.1
# turns merged native stderr into terminating errors under 'Stop', so native
# calls run under 'Continue' and their exit codes are checked explicitly.
function Invoke-NativeChecked {
    param(
        [Parameter(Mandatory)][string]$FilePath,
        [Parameter(Mandatory)][string[]]$Arguments,
        [Parameter(Mandatory)][string]$FailureMessage
    )
    $Previous = $ErrorActionPreference
    $ErrorActionPreference = 'Continue'
    & $FilePath @Arguments 2>&1 | ForEach-Object { Write-Host $_ }
    $Code = $LASTEXITCODE
    $ErrorActionPreference = $Previous
    if ($Code -ne 0) { throw "$FailureMessage (exit $Code)." }
}

function Invoke-NativeCapture {
    param(
        [Parameter(Mandatory)][string]$FilePath,
        [Parameter(Mandatory)][string[]]$Arguments
    )
    $Previous = $ErrorActionPreference
    $ErrorActionPreference = 'Continue'
    $Output = & $FilePath @Arguments 2>&1 | Out-String
    $Code = $LASTEXITCODE
    $ErrorActionPreference = $Previous
    return [pscustomobject]@{ Output = $Output.Trim(); Code = $Code }
}

function Assert-Sha256([string]$Path, [string]$Expected, [string]$Label) {
    if (-not (Test-Path -LiteralPath $Path -PathType Leaf)) { throw "$Label not found at $Path" }
    $Actual = (Get-FileHash -LiteralPath $Path -Algorithm SHA256).Hash
    if ($Actual -ine $Expected) {
        throw "$Label SHA-256 mismatch. Expected $Expected; got $Actual ($Path)."
    }
}

$Git = Get-OptionalCommand 'git'
$Cargo = Get-OptionalCommand 'cargo'
$Python = Get-OptionalCommand 'python'

$ToolchainFile = Join-Path $Root 'dependencies\wgpu-native\rust-toolchain.toml'
$ToolchainMatch = Select-String -LiteralPath $ToolchainFile -Pattern '^\s*channel\s*=\s*"([^"]+)"' | Select-Object -First 1
if (-not $ToolchainMatch) { throw "No channel found in $ToolchainFile" }
$Toolchain = $ToolchainMatch.Matches[0].Groups[1].Value
$Rustc = Invoke-NativeCapture 'rustc' @("+$Toolchain", '--version')
if ($Rustc.Code -ne 0) {
    throw "Rust toolchain $Toolchain is not installed. Run: rustup toolchain install $Toolchain --profile minimal"
}
$RustcVersion = $Rustc.Output

function Resolve-LibClang {
    $Candidates = @()
    if ($LlvmDir) { $Candidates += (Join-Path $LlvmDir 'bin') }
    if ($env:LIBCLANG_PATH) { $Candidates += $env:LIBCLANG_PATH }
    if ($env:LLVM_DIR) { $Candidates += (Join-Path $env:LLVM_DIR 'bin') }
    $Candidates += 'C:\Program Files\LLVM\bin'
    foreach ($Candidate in $Candidates) {
        if ($Candidate -and (Test-Path -LiteralPath (Join-Path $Candidate 'libclang.dll') -PathType Leaf)) {
            return (Resolve-Path -LiteralPath $Candidate).Path
        }
    }
    throw @"
libclang.dll was not found. Alicorn's build runs bindgen instead of stale pre-generated bindings.
Set LIBCLANG_PATH (or pass -LlvmDir) to an LLVM bin directory containing libclang.dll.
Pinned LLVM 23.1.5:
  https://github.com/llvm/llvm-project/releases/download/llvmorg-23.1.5/clang+llvm-23.1.5-x86_64-pc-windows-msvc.tar.zst
  SHA-256 B2BE33385DDC86E83511417A060DE927AE8B09D1F3017CC3CDCE5C73CD5029D7
Extract bin/libclang.dll and lib/clang/*/include.
"@
}

$LibClangPath = Resolve-LibClang
$LibClangDll = Join-Path $LibClangPath 'libclang.dll'
$LibClangSha = (Get-FileHash -LiteralPath $LibClangDll -Algorithm SHA256).Hash
$ClangIncludes = Get-ChildItem -Path (Join-Path (Split-Path -Parent $LibClangPath) 'lib\clang\*\include') -Directory -ErrorAction SilentlyContinue | Select-Object -First 1
if (-not $ClangIncludes) {
    throw "clang resource includes (lib/clang/*/include) not found next to $LibClangPath; bindgen cannot parse headers without them."
}

# Prepare the pinned upstream source at a stable absolute path so repeated
# builds hash reproducibly. Local modifications are discarded deliberately:
# this build directory is owned by the script.
if (-not (Test-Path -LiteralPath (Join-Path $Source '.git'))) {
    New-Item -ItemType Directory -Force -Path $Source | Out-Null
    Invoke-NativeChecked $Git @('-C', $Source, 'init', '--quiet') 'git init failed for wgpu-native build source'
    Invoke-NativeChecked $Git @('-C', $Source, 'remote', 'add', 'origin', $UpstreamRepository) 'git remote add failed'
} else {
    Invoke-NativeChecked $Git @('-C', $Source, 'remote', 'set-url', 'origin', $UpstreamRepository) 'git remote set-url failed'
}
$Tag = Invoke-NativeCapture $Git @('-C', $Source, 'rev-parse', '--verify', '--quiet', "refs/tags/$UpstreamTag^{commit}")
if ($Tag.Code -ne 0 -or $Tag.Output -ne $UpstreamCommit) {
    Invoke-NativeChecked $Git @('-C', $Source, 'fetch', '--quiet', '--tags', '--force', 'origin') "git fetch failed for $UpstreamRepository"
}
Invoke-NativeChecked $Git @('-C', $Source, '-c', 'advice.detachedHead=false', 'checkout', '--quiet', '--force', '--detach', $UpstreamCommit) "git checkout $UpstreamCommit failed"
Invoke-NativeChecked $Git @('-C', $Source, 'reset', '--quiet', '--hard', $UpstreamCommit) 'git reset failed'
Invoke-NativeChecked $Git @('-C', $Source, 'clean', '-ffdxq') 'git clean failed'
Invoke-NativeChecked $Git @('-C', $Source, 'submodule', 'sync', '--quiet') 'git submodule sync failed'
Invoke-NativeChecked $Git @('-C', $Source, 'submodule', 'update', '--init', '--recursive', '--force', '--quiet') 'git submodule update failed'
$Head = Invoke-NativeCapture $Git @('-C', $Source, 'rev-parse', 'HEAD')
if ($Head.Output -ne $UpstreamCommit) { throw "Upstream checkout is $($Head.Output), expected $UpstreamCommit." }

# Apply the minimal documented patch set in order.
$Patch650 = Join-Path $PatchDirectory $Patch650Name
Assert-Sha256 $Patch650 $Patch650Sha $Patch650Name
Invoke-NativeChecked $Git @('-C', $Source, 'apply', '--check', $Patch650) "$Patch650Name does not apply to $UpstreamCommit"
Invoke-NativeChecked $Git @('-C', $Source, 'apply', $Patch650) "Applying $Patch650Name failed"
$AppliedPatches = @("$Patch650Name=$Patch650Sha")
if ($MemoryHints) {
    $PatchHints = Join-Path $PatchDirectory $PatchHintsName
    Assert-Sha256 $PatchHints $PatchHintsSha $PatchHintsName
    Invoke-NativeChecked $Git @('-C', $Source, 'apply', '--check', $PatchHints) "$PatchHintsName does not apply after $Patch650Name"
    Invoke-NativeChecked $Git @('-C', $Source, 'apply', $PatchHints) "Applying $PatchHintsName failed"
    $AppliedPatches += "$PatchHintsName=$PatchHintsSha"
}

$Variant = if ($MemoryHints) { '650-memory-hints' } else { '650' }
$TargetDir = Join-Path $DistRoot "target-$Variant"
$env:LIBCLANG_PATH = $LibClangPath
$env:WGPU_NATIVE_VERSION = $UpstreamTag

$BuildFlags = @()
function Invoke-CargoBuild {
    param([switch]$Clean)
    if ($Clean -and (Test-Path -LiteralPath $TargetDir)) { Remove-Item -Recurse -Force -LiteralPath $TargetDir }
    $env:CARGO_TARGET_DIR = $TargetDir
    if ($Target -like '*windows-msvc*') {
        # MSVC's linker otherwise writes the wall-clock timestamp and a random
        # PDB GUID into the PE image. /Brepro makes the final link deterministic.
        $BuildFlags = @('-C', 'link-arg=/Brepro')
        $CargoArgs = @("+$Toolchain", 'rustc', '--manifest-path', (Join-Path $Source 'Cargo.toml'), '--release', '--locked', '--target', $Target, '--lib', '--') + $BuildFlags
        Invoke-NativeChecked $Cargo $CargoArgs "cargo rustc failed for wgpu-native $UpstreamTag"
    } else {
        $CargoArgs = @("+$Toolchain", 'build', '--manifest-path', (Join-Path $Source 'Cargo.toml'), '--release', '--locked', '--target', $Target)
        Invoke-NativeChecked $Cargo $CargoArgs "cargo build failed for wgpu-native $UpstreamTag"
    }
    return (Join-Path $TargetDir "$Target\release")
}

$ReleaseDir = Invoke-CargoBuild -Clean:$Reproducible
$SharedName = switch ($Target) {
    'x86_64-pc-windows-msvc' { 'wgpu_native.dll' }
    'x86_64-unknown-linux-gnu' { 'libwgpu_native.so' }
    'aarch64-unknown-linux-gnu' { 'libwgpu_native.so' }
    'aarch64-apple-darwin' { 'libwgpu_native.dylib' }
    'x86_64-apple-darwin' { 'libwgpu_native.dylib' }
    default { throw "Unsupported target '$Target' for the Alicorn wgpu-native distribution." }
}
$SharedSource = Join-Path $ReleaseDir $SharedName
if (-not (Test-Path -LiteralPath $SharedSource -PathType Leaf)) {
    throw "Cargo did not produce $SharedName at $SharedSource."
}
$FirstSha = (Get-FileHash -LiteralPath $SharedSource -Algorithm SHA256).Hash
$Reproducibility = 'not-run'
if ($Reproducible) {
    $ReleaseDir = Invoke-CargoBuild -Clean
    $SecondSha = (Get-FileHash -LiteralPath (Join-Path $ReleaseDir $SharedName) -Algorithm SHA256).Hash
    if ($SecondSha -ne $FirstSha) {
        throw "wgpu-native $SharedName is not reproducible: $FirstSha then $SecondSha."
    }
    $Reproducibility = 'verified'
    Write-Host "Reproducible: two clean builds produced $FirstSha"
}

if (Test-Path -LiteralPath $OutputPath) { Remove-Item -Recurse -Force -LiteralPath $OutputPath }
New-Item -ItemType Directory -Force -Path (Join-Path $OutputPath 'lib') | Out-Null
New-Item -ItemType Directory -Force -Path (Join-Path $OutputPath 'include\webgpu') | Out-Null
New-Item -ItemType Directory -Force -Path (Join-Path $OutputPath 'licenses') | Out-Null
New-Item -ItemType Directory -Force -Path (Join-Path $OutputPath 'wgpu-native-meta\patches') | Out-Null

$SupportNames = switch ($Target) {
    'x86_64-pc-windows-msvc' { @('wgpu_native.dll.lib', 'wgpu_native.lib') }
    default { @('libwgpu_native.a') }
}
foreach ($Name in @($SharedName) + $SupportNames) {
    $Candidate = Join-Path $ReleaseDir $Name
    if (Test-Path -LiteralPath $Candidate -PathType Leaf) {
        Copy-Item -LiteralPath $Candidate -Destination (Join-Path $OutputPath "lib\$Name") -Force
    } elseif ($Name -eq $SharedName) {
        throw "Missing shared library $Candidate."
    }
}
Copy-Item -LiteralPath (Join-Path $Source 'ffi\wgpu.h') -Destination (Join-Path $OutputPath 'include\webgpu\wgpu.h') -Force
Copy-Item -LiteralPath (Join-Path $Source 'ffi\webgpu-headers\webgpu.h') -Destination (Join-Path $OutputPath 'include\webgpu\webgpu.h') -Force
Copy-Item -LiteralPath (Join-Path $Source 'LICENSE.APACHE') -Destination (Join-Path $OutputPath 'licenses\LICENSE-APACHE.txt') -Force
Copy-Item -LiteralPath (Join-Path $Source 'LICENSE.MIT') -Destination (Join-Path $OutputPath 'licenses\LICENSE-MIT.txt') -Force
Copy-Item -LiteralPath (Join-Path $Source 'Cargo.lock') -Destination (Join-Path $OutputPath 'wgpu-native-meta\Cargo.lock') -Force

$NoticeArgs = @(
    (Join-Path $PSScriptRoot 'wgpu_native_notices.py'),
    '--source', $Source,
    '--out', (Join-Path $OutputPath 'licenses'),
    '--cargo', $Cargo,
    '--toolchain', $Toolchain,
    '--upstream-commit', $UpstreamCommit
)
foreach ($Patch in @($Patch650Name) + $(if ($MemoryHints) { @($PatchHintsName) } else { @() })) {
    Copy-Item -LiteralPath (Join-Path $PatchDirectory $Patch) -Destination (Join-Path $OutputPath "wgpu-native-meta\patches\$Patch") -Force
    $NoticeArgs += @('--patches', $Patch)
}
Invoke-NativeChecked $Python $NoticeArgs 'License notice collection failed'

$PackageArgs = @(
    (Join-Path $PSScriptRoot 'wgpu_native_package.py'),
    '--package', $OutputPath,
    '--upstream-repository', $UpstreamRepository,
    '--upstream-tag', $UpstreamTag,
    '--upstream-commit', $UpstreamCommit,
    '--memory-hints', $(if ($MemoryHints) { 'true' } else { 'false' }),
    '--target', $Target,
    '--rust-toolchain', $Toolchain,
    '--rustc-version', $RustcVersion,
    '--libclang-sha256', $LibClangSha,
    '--shared-lib', "lib/$SharedName",
    '--reproducibility', $Reproducibility
)
foreach ($Patch in $AppliedPatches) { $PackageArgs += @('--patch', $Patch) }
if ($Target -like '*windows-msvc*') { $PackageArgs += @('--build-flag', 'rustc link-arg=/Brepro') }
if ($Reproducible) { $PackageArgs += @('--repro-sha256', $FirstSha) }
Invoke-NativeChecked $Python $PackageArgs 'Package manifest failed'

$FinalSha = (Get-FileHash -LiteralPath (Join-Path $OutputPath "lib\$SharedName") -Algorithm SHA256).Hash
Write-Host "Built wgpu-native $UpstreamTag ($Variant) for $Target"
Write-Host "Binary: $OutputPath\lib\$SharedName"
Write-Host "SHA-256: $FinalSha"
Write-Host "Checksums: $OutputPath\SHA256SUMS.txt"
