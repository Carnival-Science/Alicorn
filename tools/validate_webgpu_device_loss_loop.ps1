param(
    [string]$Odin = 'C:\odin\odin.exe',
    [int]$Losses = 10,
    [ValidateSet('d3d12', 'vulkan')][string]$Backend = 'd3d12',
    [string]$OutputDir = 'out\webgpu-device-loss-loop',
    [string]$WgpuNativeDll = ''
)

# Repeated in-process device-loss regression.
#
# Builds the stress fixture with the validation hooks and runs a single process
# through N simulated device losses, checking that:
#   - every loss recovers (no abort, panic or early exit),
#   - each released generation reports no surviving textures, views, buffers,
#     bind groups or pipelines in wgpu-native's object report,
#   - the fixture finishes normally.
#
# Simulated losses call the host's normal DeviceLost callback path; the device
# stays alive. Real D3D12 removals are covered by
# docs/research/issue-337-device-loss.md (they need wgpu-native #650 and the
# host release fix).
$ErrorActionPreference = 'Stop'
$root = Split-Path -Parent $PSScriptRoot
. (Join-Path $PSScriptRoot 'common.ps1')
. (Join-Path $PSScriptRoot 'app_tools.ps1')
$Odin = Resolve-AlicornOdin -Requested $Odin
$AccessKit = Get-AlicornAccessKit
$outputPath = if ([System.IO.Path]::IsPathRooted($OutputDir)) { $OutputDir } else { Join-Path $root $OutputDir }
New-Item -ItemType Directory -Force -Path $outputPath | Out-Null
$executable = Join-Path $outputPath 'device_loss_loop.exe'
$seconds = [int](4 + $Losses * 2)

Push-Location $root
try {
    $previousErrorAction = $ErrorActionPreference
    $ErrorActionPreference = 'Continue'
    & $Odin build tests\fixtures\webgpu_memory_hint_stress "-collection:alicorn=$root" @($AccessKit.CompilerArguments) `
        -define:WGPU_SHARED=true -define:ALICORN_WEBGPU_TEST_D3D12_REMOVE_DEVICE=true `
        -out:$executable 2>&1 | Tee-Object -FilePath (Join-Path $outputPath 'build.log')
    $buildExit = $LASTEXITCODE
    $ErrorActionPreference = $previousErrorAction
    if ($buildExit -ne 0) { throw "Device-loss loop fixture build failed: $buildExit" }

    Stage-AlicornSdlRuntime -Odin $Odin -Executable $executable
    if ($WgpuNativeDll) {
        $dll = if ([System.IO.Path]::IsPathRooted($WgpuNativeDll)) { $WgpuNativeDll } else { Join-Path $root $WgpuNativeDll }
        if (-not (Test-Path -LiteralPath $dll -PathType Leaf) -or (Get-Item -LiteralPath $dll).Length -lt 100000) {
            throw "wgpu-native DLL not found or incomplete at '$dll'."
        }
        Copy-Item -LiteralPath $dll -Destination (Join-Path (Split-Path -Parent $executable) 'wgpu_native.dll') -Force
        Write-Host ("Staged wgpu-native DLL {0} SHA-256 {1}" -f $dll, (Get-FileHash -LiteralPath $dll -Algorithm SHA256).Hash)
    } else {
        Stage-AlicornWgpuRuntime -Odin $Odin -Executable $executable
    }

    $arguments = @(
        '--mode=animate', "--seconds=$seconds", '--cycles=4', "--backend=$Backend",
        '--test-simulate-unexpected-device-loss', "--test-device-loss-count=$Losses", '--timings'
    )
    $combinedPath = Join-Path $outputPath 'run.log'
    $previousErrorAction = $ErrorActionPreference
    $ErrorActionPreference = 'Continue'
    & $executable @arguments 2>&1 | Out-File -Encoding utf8 $combinedPath
    $exitCode = $LASTEXITCODE
    $ErrorActionPreference = $previousErrorAction
    $text = Get-Content -LiteralPath $combinedPath -Raw

    $recovered = ([regex]::Matches($text, 'WebGPU device recovered')).Count
    $lifetime = [regex]::Matches($text,
        'test lifetime: released generation=(\d+) devices=(\d+) queues=(\d+) surfaces=(\d+) textures=(\d+) views=(\d+) buffers=(\d+) bind_groups=(\d+) pipelines=(\d+)')
    $leaks = 0
    foreach ($match in $lifetime) {
        $values = @($match.Groups[2].Value, $match.Groups[3].Value, $match.Groups[5].Value, $match.Groups[6].Value,
            $match.Groups[7].Value, $match.Groups[8].Value, $match.Groups[9].Value)
        foreach ($value in $values) { if ([int]$value -ne 0) { $leaks += 1 } }
    }
    $passed = $exitCode -eq 0 -and $text -match '\[hint-stress\] result=PASS' -and
        $recovered -ge $Losses -and $lifetime.Count -ge $Losses -and $leaks -eq 0
    Write-Host ("device-loss loop: {0} (exit={1} recovered={2}/{3} lifetime_reports={4} leaked_counters={5} seconds={6})" -f
        $(if ($passed) { 'PASS' } else { 'FAIL' }), $exitCode, $recovered, $Losses, $lifetime.Count, $leaks, $seconds)
    if (-not $passed) {
        throw "Repeated device-loss regression failed; see $combinedPath"
    }
} finally {
    Pop-Location
}
