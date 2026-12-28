param([Parameter(Mandatory = $true)][string]$WgpuNative)

# Checks that Alicorn's WGPU_Device_Extras has the size, offsets and enum values
# of WGPUDeviceExtras in a wgpu-native checkout. The Odin half is the #assert
# block in host/presentation/wgpu_device_extras.odin; this compiles the C half.
# The checkout needs wgpu-native#619 and its webgpu-headers submodule.
$ErrorActionPreference = 'Stop'
. "$PSScriptRoot\common.ps1"
Initialize-AlicornMsvcEnvironment
$ffi = Join-Path (Resolve-Path -LiteralPath $WgpuNative) 'ffi'
& cl /nologo /std:c11 /Zs "/I$ffi" "/I$ffi\webgpu-headers" (Join-Path $PSScriptRoot 'check_wgpu_device_extras.c')
if ($LASTEXITCODE -ne 0) { throw 'WGPUDeviceExtras does not match host/presentation/wgpu_device_extras.odin.' }
Write-Host 'WGPUDeviceExtras layout PASS'
