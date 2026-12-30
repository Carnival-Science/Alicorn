param(
    [string]$Odin = 'C:\odin\odin.exe',
    [string]$PackageDir = 'out\wgpu-native-dist\package',
    [int]$Losses = 10,
    [switch]$IncludeVulkan,
    [string]$OutputDir = 'out\validation\wgpu-distribution'
)

# Validate an Alicorn-built wgpu-native distribution package against the real
# GPU: verify every published checksum, then run the repeated device-loss loop,
# the descriptor stress probe and the memory probe with the package's library.
# See docs/research/issue-292-wgpu-distribution-2026-12-29.md.
$ErrorActionPreference = 'Stop'
$root = Split-Path -Parent $PSScriptRoot
. (Join-Path $PSScriptRoot 'common.ps1')
. (Join-Path $PSScriptRoot 'app_tools.ps1')
$Odin = Resolve-AlicornOdin -Requested $Odin
$AccessKit = Get-AlicornAccessKit
$package = if ([System.IO.Path]::IsPathRooted($PackageDir)) { $PackageDir } else { Join-Path $root $PackageDir }
$package = (Resolve-Path -LiteralPath $package).Path
$outputPath = if ([System.IO.Path]::IsPathRooted($OutputDir)) { $OutputDir } else { Join-Path $root $OutputDir }
New-Item -ItemType Directory -Force -Path $outputPath | Out-Null
$outputPath = (Resolve-Path -LiteralPath $outputPath).Path

$sumsPath = Join-Path $package 'SHA256SUMS.txt'
if (-not (Test-Path -LiteralPath $sumsPath)) { throw "Package has no SHA256SUMS.txt: $sumsPath" }
$checked = 0
foreach ($line in Get-Content -LiteralPath $sumsPath) {
    if ([string]::IsNullOrWhiteSpace($line)) { continue }
    if ($line -notmatch '^([0-9a-fA-F]{64})  (.+)$') { throw "Malformed SHA256SUMS line: $line" }
    $expected = $Matches[1]
    $relative = $Matches[2]
    $file = Join-Path $package $relative
    if (-not (Test-Path -LiteralPath $file -PathType Leaf)) { throw "Checksummed file missing: $relative" }
    $actual = (Get-FileHash -LiteralPath $file -Algorithm SHA256).Hash
    if ($actual -ine $expected) { throw "Checksum mismatch for $relative`: expected $expected got $actual" }
    $checked += 1
}
$manifestPath = Join-Path $package 'wgpu-native-meta\build-manifest.json'
$manifest = Get-Content -LiteralPath $manifestPath -Raw | ConvertFrom-Json
$dll = Join-Path $package $manifest.binary.path
if (-not (Test-Path -LiteralPath $dll -PathType Leaf)) { throw "Manifest binary missing: $dll" }
$dllSha = (Get-FileHash -LiteralPath $dll -Algorithm SHA256).Hash
if ($dllSha -ine $manifest.binary.sha256) { throw "Manifest binary SHA mismatch: $dllSha vs $($manifest.binary.sha256)" }
Write-Host "Package verified: $checked files, binary $($manifest.binary.path) SHA-256 $dllSha"
Write-Host "Upstream $($manifest.upstream.tag) @ $($manifest.upstream.commit); memoryHints=$($manifest.memoryHints); reproducibility=$($manifest.reproducibility.status)"

$summary = [ordered]@{
    package = $package
    binary = $manifest.binary.path
    binarySha256 = $dllSha
    upstreamCommit = $manifest.upstream.commit
    memoryHints = $manifest.memoryHints
    checksummedFiles = $checked
    checks = [ordered]@{}
}

# 1. Repeated device-loss loop, 10 simulated losses in one process.
$loopOut = Join-Path $outputPath 'device-loss-d3d12'
& (Join-Path $PSScriptRoot 'validate_webgpu_device_loss_loop.ps1') -Odin $Odin -Losses $Losses `
    -Backend 'd3d12' -OutputDir $loopOut -WgpuNativeDll $dll
if ($LASTEXITCODE -ne 0) { throw 'Device-loss loop failed against the distribution DLL.' }
$summary.checks.device_loss_d3d12 = 'PASS'
if ($IncludeVulkan) {
    $vulkanOut = Join-Path $outputPath 'device-loss-vulkan'
    & (Join-Path $PSScriptRoot 'validate_webgpu_device_loss_loop.ps1') -Odin $Odin -Losses $Losses `
        -Backend 'vulkan' -OutputDir $vulkanOut -WgpuNativeDll $dll
    if ($LASTEXITCODE -ne 0) { throw 'Vulkan device-loss loop failed against the distribution DLL.' }
    $summary.checks.device_loss_vulkan = 'PASS'
}

# 2. Descriptor stress against the distribution DLL.
$stressOut = Join-Path $outputPath 'descriptor-stress'
$stressArgs = @{
    Odin = $Odin
    OutputDir = $stressOut
    WgpuNativeDll = $dll
}
if ($IncludeVulkan) { $stressArgs.IncludeVulkan = $true }
& (Join-Path $PSScriptRoot 'validate_webgpu_descriptor_stress.ps1') @stressArgs
if ($LASTEXITCODE -ne 0) { throw 'Descriptor stress failed against the distribution DLL.' }
$summary.checks.descriptor_stress = 'PASS'

# 3. Memory probe against the distribution DLL.
$probeOut = Join-Path $outputPath 'memory-probe'
New-Item -ItemType Directory -Force -Path $probeOut | Out-Null
$probeExe = Join-Path $probeOut 'webgpu_memory_probe.exe'
Push-Location $root
try {
    $previousErrorAction = $ErrorActionPreference
    $ErrorActionPreference = 'Continue'
    & $Odin build tests\fixtures\webgpu_memory_probe "-collection:alicorn=$root" @($AccessKit.CompilerArguments) `
        -define:WGPU_SHARED=true -o:speed "-out:$probeExe" 2>&1 |
        Tee-Object -FilePath (Join-Path $probeOut 'build.log')
    $buildExit = $LASTEXITCODE
    $ErrorActionPreference = $previousErrorAction
    if ($buildExit -ne 0) { throw "Memory probe build failed: $buildExit" }
    Stage-AlicornSdlRuntime -Odin $Odin -Executable $probeExe
    Copy-Item -LiteralPath $dll -Destination (Join-Path $probeOut 'wgpu_native.dll') -Force

    $probeResults = @()
    foreach ($scene in @('empty', 'scratchpad')) {
        foreach ($backend in $(if ($IncludeVulkan) { @('d3d12', 'vulkan') } else { @('d3d12') })) {
            $result = & (Join-Path $PSScriptRoot 'measure_webgpu_memory.ps1') -Executable $probeExe `
                -Arguments @("--scene=$scene", "--backend=$backend") -SampleCount 3 -SampleDelayMs 200 `
                -HoldMs 2000 -TimeoutMs 20000
            $entry = [ordered]@{
                scene = $scene
                backend = $backend
                result = $result
            }
            $probeResults += $entry
            Write-Host ("memory probe scene={0} backend={1}: private={2} MiB dedicated={3} MiB shared={4} MiB" -f
                $scene, $result.Backend, $result.PrivateMiB, $result.GpuDedicatedMiB, $result.GpuSharedMiB)
            if ($null -eq $result -or $result.PrivateMiB -le 0) {
                throw "Memory probe returned no private memory for scene=$scene backend=$backend."
            }
            if ($result.Backend -ne $backend) {
                throw "Memory probe for scene=$scene expected backend=$backend, got '$($result.Backend)'."
            }
        }
    }
    $summary.checks.memory_probe = $probeResults
} finally {
    Pop-Location
}

$summaryPath = Join-Path $outputPath 'summary.json'
$summary | ConvertTo-Json -Depth 8 | Set-Content -LiteralPath $summaryPath -Encoding utf8
Write-Host "wgpu-native distribution validation PASS: $summaryPath"
