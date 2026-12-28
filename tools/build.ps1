param(
    [Parameter(Position=0)][string]$Target,
    [string]$Odin,
    [string]$Output,
    [switch]$File,
    [switch]$Release,
    [switch]$WebGPU,
    [ValidateSet('WebGPU', 'SDL_GPU')][string]$Renderer = 'WebGPU',
    [string]$AliKitRoot,
    [string[]]$OdinArgs = @()
)

$ErrorActionPreference = 'Stop'
if ([string]::IsNullOrWhiteSpace($Target)) { throw 'Usage: .\tools\build.ps1 TARGET [-Odin PATH] [-Output FILE] [-File] [-Release] [-WebGPU] [-OdinArgs @(...)]' }
. "$PSScriptRoot\app_tools.ps1"
$AlicornRoot = (Resolve-Path -LiteralPath (Join-Path $PSScriptRoot '..')).Path
$Resolved = Resolve-AlicornAppTarget -Target $Target -File:$File -Output $Output -AlicornRoot $AlicornRoot
$Odin = Resolve-AlicornOdin -Requested $Odin
if ($env:OS -eq 'Windows_NT') { $null = Assert-AlicornSdlRuntime -Odin $Odin }
$AccessKit = Get-AlicornAccessKit
$Collections = Get-AlicornAppCollections -PackageRoot $Resolved.PackageRoot -AlicornRoot $AlicornRoot -AliKitRoot $AliKitRoot
$RendererArgs = Get-AlicornRendererArguments -Arguments $OdinArgs -WebGPU:$WebGPU -Renderer $Renderer
$CompilerArgs = @('build') + @($Resolved.OdinTarget) + $Collections + @($AccessKit.CompilerArguments) + @("-out:$($Resolved.Executable)") + $RendererArgs
$HasOptimizationArgument = @($OdinArgs | Where-Object { $_ -match '^-o:' }).Count -gt 0
if ($Release -and -not $HasOptimizationArgument) { $CompilerArgs += '-o:speed' }
New-Item -ItemType Directory -Force -Path (Split-Path -Parent $Resolved.Executable) | Out-Null
& $Odin @CompilerArgs
if ($LASTEXITCODE -ne 0) { exit $LASTEXITCODE }
if ($env:OS -eq 'Windows_NT') {
    Stage-AlicornSdlRuntime -Odin $Odin -Executable $Resolved.Executable
    if (Test-AlicornWgpuShared -Arguments $RendererArgs -WebGPU:$WebGPU -Renderer $Renderer) {
        Stage-AlicornWgpuRuntime -Odin $Odin -Executable $Resolved.Executable
    }
}
Write-Host "Built $($Resolved.Executable)"
