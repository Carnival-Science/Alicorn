param(
    [Parameter(Position=0, Mandatory)][string]$Target,
    [string]$Odin,
    [switch]$File,
    [switch]$WebGPU,
    [string]$AliKitRoot,
    [string[]]$OdinArgs = @()
)

$ErrorActionPreference = 'Stop'
. "$PSScriptRoot\app_tools.ps1"
$AlicornRoot = (Resolve-Path -LiteralPath (Join-Path $PSScriptRoot '..')).Path
$Resolved = Resolve-AlicornAppTarget -Target $Target -File:$File -AlicornRoot $AlicornRoot
$Odin = Resolve-AlicornOdin -Requested $Odin
$AccessKit = Get-AlicornAccessKit
$Collections = Get-AlicornAppCollections -PackageRoot $Resolved.PackageRoot -AlicornRoot $AlicornRoot -AliKitRoot $AliKitRoot
$RendererArgs = Get-AlicornRendererArguments -Arguments $OdinArgs -WebGPU:$WebGPU
$CompilerArgs = @('check') + @($Resolved.OdinTarget) + $Collections + @($AccessKit.CompilerArguments) + @('-no-entry-point') + $RendererArgs
& $Odin @CompilerArgs
exit $LASTEXITCODE
