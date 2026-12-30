param(
    [Parameter(Position=0)][string]$Target,
    [string]$Odin,
    [string]$Output,
    [switch]$File,
    [switch]$Release,
    [switch]$WebGPU,
    [ValidateSet('WebGPU', 'SDL_GPU')][string]$Renderer = 'WebGPU',
    [string[]]$OdinArgs = @(),
    # Print what a build needs as JSON and do not build. See docs/build-contract.md.
    [switch]$PrintConfig
)

$ErrorActionPreference = 'Stop'
if ([string]::IsNullOrWhiteSpace($Target) -and -not $PrintConfig) { throw 'Usage: .\tools\build.ps1 TARGET [-Odin PATH] [-Output FILE] [-File] [-Release] [-WebGPU] [-Renderer WebGPU|SDL_GPU] [-OdinArgs @(...)], or .\tools\build.ps1 -PrintConfig [options]' }
. "$PSScriptRoot\app_tools.ps1"
$AlicornRoot = (Resolve-Path -LiteralPath (Join-Path $PSScriptRoot '..')).Path
if ([string]::IsNullOrWhiteSpace($Target)) { $Target = $AlicornRoot }
$Resolved = Resolve-AlicornAppTarget -Target $Target -File:$File -Output $Output -AlicornRoot $AlicornRoot
$Odin = Resolve-AlicornOdin -Requested $Odin
if ($env:OS -eq 'Windows_NT') { $null = Assert-AlicornSdlRuntime -Odin $Odin }
$AccessKit = Get-AlicornAccessKit
$Collections = Get-AlicornAppCollections -PackageRoot $Resolved.PackageRoot -AlicornRoot $AlicornRoot
$Arguments = Get-AlicornOdinArguments -Collections $Collections -AccessKit $AccessKit -OdinArgs $OdinArgs -WebGPU:$WebGPU -Renderer $Renderer -Release:$Release
# The final arguments decide: a define in -OdinArgs overrides -Renderer.
$WgpuShared = Test-AlicornWgpuShared -Arguments $Arguments
if ($PrintConfig) {
    if ($env:OS -ne 'Windows_NT') { throw 'Use tools/build.sh --print-config on macOS and Linux.' }
    . "$PSScriptRoot\build_config.ps1"
    $Config = Get-AlicornBuildConfig -AlicornRoot $AlicornRoot -Odin $Odin -AccessKit $AccessKit -Arguments $Arguments -WgpuShared:$WgpuShared
    # Through the pipeline, so that a script can also assign the result.
    ConvertTo-Json -InputObject $Config -Depth 8
    exit 0
}
if ($WgpuShared) { $null = Resolve-AlicornWgpuNative -Odin $Odin }
$CompilerArgs = @('build') + @($Resolved.OdinTarget) + $Arguments + @("-out:$($Resolved.Executable)")
New-Item -ItemType Directory -Force -Path (Split-Path -Parent $Resolved.Executable) | Out-Null
& $Odin @CompilerArgs
if ($LASTEXITCODE -ne 0) { exit $LASTEXITCODE }
if ($env:OS -eq 'Windows_NT') {
    Stage-AlicornSdlRuntime -Odin $Odin -Executable $Resolved.Executable
    if ($WgpuShared) { Stage-AlicornWgpuRuntime -Odin $Odin -Executable $Resolved.Executable }
}
Write-Host "Built $($Resolved.Executable)"
