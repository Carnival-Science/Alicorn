param(
    [string]$Odin,
    [switch]$IncludeVulkan,
    [string]$OutputDir = 'out\validation\webgpu-descriptor-stress',
    [string]$WgpuNativeDll = ''
)

# Issue #292 P1: exercise the default restricted-backend/16,384-binding WebGPU
# configuration against image-heavy, churn, font-atlas-growth, and repeated
# secondary-window workloads, then prove the descriptor limit is effective with
# a negative control. Requires a real GPU. See docs/validation/
# issue-292-wgpu-limits-2026-12-08.md.
$ErrorActionPreference = 'Stop'
. "$PSScriptRoot\common.ps1"
$Odin = Resolve-AlicornOdin -Requested $Odin
$RepoRoot = (Resolve-Path -LiteralPath (Join-Path $PSScriptRoot '..')).Path
$AccessKit = Get-AlicornAccessKit
New-Item -ItemType Directory -Force -Path $OutputDir | Out-Null
$OutputDir = (Resolve-Path -LiteralPath $OutputDir).Path
$Executable = Join-Path $OutputDir 'webgpu_descriptor_stress.exe'

$previousErrorAction = $ErrorActionPreference
$ErrorActionPreference = 'Continue'
& $Odin build (Join-Path $RepoRoot 'tests\fixtures\webgpu_descriptor_stress') `
    "-collection:alicorn=$RepoRoot" -define:WGPU_SHARED=true `
    "-out:$Executable" @($AccessKit.CompilerArguments) 2>&1 | ForEach-Object { Write-Output $_ }
$buildExit = $LASTEXITCODE
$ErrorActionPreference = $previousErrorAction
if ($buildExit -ne 0) { exit $buildExit }

$odinRoot = Split-Path -Parent $Odin
Copy-Item (Join-Path $odinRoot 'vendor\sdl3\SDL3.dll') (Join-Path $OutputDir 'SDL3.dll') -Force
if ($WgpuNativeDll) {
    $dll = if ([System.IO.Path]::IsPathRooted($WgpuNativeDll)) { $WgpuNativeDll } else { Join-Path $RepoRoot $WgpuNativeDll }
    if (-not (Test-Path -LiteralPath $dll -PathType Leaf) -or (Get-Item -LiteralPath $dll).Length -lt 100000) {
        throw "wgpu-native DLL not found or incomplete at '$dll'."
    }
    Copy-Item -LiteralPath $dll -Destination (Join-Path $OutputDir 'wgpu_native.dll') -Force
    Write-Host ("Staged wgpu-native DLL {0} SHA-256 {1}" -f $dll, (Get-FileHash -LiteralPath $dll -Algorithm SHA256).Hash)
} else {
    Copy-Item (Join-Path $odinRoot 'vendor\wgpu\lib\wgpu-windows-x86_64-msvc-release\lib\wgpu_native.dll') `
        (Join-Path $OutputDir 'wgpu_native.dll') -Force
}

function Invoke-StressArguments {
    param([string]$Name, [string[]]$Arguments, [string]$ExpectedPattern, [switch]$ExpectFailure)
    $log = Join-Path $OutputDir ($Name + '.log')
    $previousErrorAction = $ErrorActionPreference
    $ErrorActionPreference = 'Continue'
    & $Executable @Arguments *> $log
    $exitCode = $LASTEXITCODE
    $ErrorActionPreference = $previousErrorAction
    $text = if (Test-Path -LiteralPath $log) { Get-Content -LiteralPath $log -Raw } else { '' }
    if ($ExpectFailure) {
        $ok = $exitCode -ne 0 -and $text -match $ExpectedPattern
        Write-Host ("{0} {1} (expected failure exit={2})" -f $Name, $(if ($ok) { 'PASS' } else { 'FAIL' }), $exitCode)
        return $ok
    }
    $ok = $exitCode -eq 0 -and $text -match $ExpectedPattern `
        -and $text -notmatch 'uncaptured (device|WebGPU) error' `
        -and $text -notmatch 'uncaptured device error' `
        -and $text -notmatch '\bFAIL\b'
    Write-Host ("{0} {1} exit={2}" -f $Name, $(if ($ok) { 'PASS' } else { 'FAIL' }), $exitCode)
    if (-not $ok) { Write-Host $text }
    return $ok
}

$allPassed = $true
$baseModes = @(
    @{ Name = 'images'; Pattern = 'images PASS retained_images=2048' },
    @{ Name = 'churn'; Pattern = 'churn PASS batches=32 created=4096' },
    @{ Name = 'fonts'; Pattern = 'fonts PASS .*atlas_pages_end=[1-9]' },
    @{ Name = 'windows'; Pattern = 'windows PASS cycles=6' }
)
foreach ($mode in $baseModes) {
    $allPassed = (Invoke-StressArguments -Name ("default-" + $mode.Name) `
        -Arguments @("--mode=$($mode.Name)") -ExpectedPattern $mode.Pattern) -and $allPassed
}
if ($IncludeVulkan) {
    foreach ($mode in $baseModes) {
        $allPassed = (Invoke-StressArguments -Name ("vulkan-" + $mode.Name) `
            -Arguments @("--mode=$($mode.Name)", '--backend=vulkan') -ExpectedPattern $mode.Pattern) -and $allPassed
    }
}

$allPassed = (Invoke-StressArguments -Name 'capacity-default' `
    -Arguments @('--mode=capacity') `
    -ExpectedPattern 'capacity PASS configured=16384 per_instance=16320 instances=1 created_total=16320') -and $allPassed
$allPassed = (Invoke-StressArguments -Name 'capacity-two-instances' `
    -Arguments @('--mode=capacity', '--instances=2', '--per-instance=8192') `
    -ExpectedPattern 'capacity PASS configured=16384 per_instance=8192 instances=2 created_total=16384') -and $allPassed
$allPassed = (Invoke-StressArguments -Name 'capacity-negative-control' `
    -Arguments @('--mode=capacity', '--wgpu-max-bindings=64', '--per-instance=80') `
    -ExpectedPattern '(Validation Error(?s).*Not enough memory left)|(capacity device lost .*Out of memory)' `
    -ExpectFailure) -and $allPassed

if ($allPassed) {
    Write-Host 'WebGPU descriptor stress PASS'
    exit 0
}
Write-Host 'WebGPU descriptor stress FAIL'
exit 1
