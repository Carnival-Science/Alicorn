param(
    [Parameter(Position=0, Mandatory)][string]$Target,
    [string]$Odin,
    [switch]$File,
    [switch]$WebGPU,
    [ValidateSet('WebGPU', 'SDL_GPU')][string]$Renderer = 'WebGPU',
    [string]$AliKitRoot,
    [string[]]$OdinArgs = @()
)

$ErrorActionPreference = 'Stop'
. "$PSScriptRoot\app_tools.ps1"
$AlicornRoot = (Resolve-Path -LiteralPath (Join-Path $PSScriptRoot '..')).Path
$Resolved = Resolve-AlicornAppTarget -Target $Target -File:$File -AlicornRoot $AlicornRoot
$Odin = Resolve-AlicornOdin -Requested $Odin
if ($env:OS -eq 'Windows_NT') { $null = Assert-AlicornSdlRuntime -Odin $Odin }
$AccessKit = Get-AlicornAccessKit
$Collections = Get-AlicornAppCollections -PackageRoot $Resolved.PackageRoot -AlicornRoot $AlicornRoot -AliKitRoot $AliKitRoot
$RendererArgs = Get-AlicornRendererArguments -Arguments $OdinArgs -WebGPU:$WebGPU -Renderer $Renderer
$CompilerArgs = @('test') + @($Resolved.OdinTarget) + $Collections + @($AccessKit.CompilerArguments) + @("-out:$($Resolved.TestExecutable)") + $RendererArgs
if ($env:OS -eq 'Windows_NT') {
    Stage-AlicornSdlRuntime -Odin $Odin -Executable $Resolved.TestExecutable
    if (Test-AlicornWgpuShared -Arguments $RendererArgs -WebGPU:$WebGPU -Renderer $Renderer) {
        Stage-AlicornWgpuRuntime -Odin $Odin -Executable $Resolved.TestExecutable
    }
}
& $Odin @CompilerArgs
exit $LASTEXITCODE
