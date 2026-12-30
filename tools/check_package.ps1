param(
    [Parameter(Position=0, Mandatory)][string]$Target,
    [string]$Odin,
    [switch]$File,
    [switch]$WebGPU,
    [ValidateSet('WebGPU', 'SDL_GPU')][string]$Renderer = 'WebGPU',
    [string[]]$OdinArgs = @()
)

$ErrorActionPreference = 'Stop'
. "$PSScriptRoot\app_tools.ps1"
$AlicornRoot = (Resolve-Path -LiteralPath (Join-Path $PSScriptRoot '..')).Path
$Resolved = Resolve-AlicornAppTarget -Target $Target -File:$File -AlicornRoot $AlicornRoot
$Odin = Resolve-AlicornOdin -Requested $Odin
$AccessKit = Get-AlicornAccessKit
if (Test-AlicornWgpuShared -Arguments $OdinArgs -WebGPU:$WebGPU) { $null = Resolve-AlicornWgpuNative -Odin $Odin }
$Collections = Get-AlicornAppCollections -PackageRoot $Resolved.PackageRoot -AlicornRoot $AlicornRoot
$RendererArgs = Get-AlicornRendererArguments -Arguments $OdinArgs -WebGPU:$WebGPU -Renderer $Renderer
# Odin's check command validates source and collections but does not link, so
# it rejects the linker-only flags returned by the AccessKit bootstrap.
$CheckAccessKitArguments = @($AccessKit.CompilerArguments | Where-Object { $_ -notlike '-extra-linker-flags:*' })
$CompilerArgs = @('check') + @($Resolved.OdinTarget) + $Collections + $CheckAccessKitArguments + @('-no-entry-point') + $RendererArgs
& $Odin @CompilerArgs
exit $LASTEXITCODE
