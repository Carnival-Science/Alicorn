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
$Arguments = Get-AlicornOdinArguments -Collections $Collections -AccessKit $AccessKit -OdinArgs $OdinArgs -WebGPU:$WebGPU -Renderer $Renderer
$CompilerArgs = @('test') + @($Resolved.OdinTarget) + $Arguments + @("-out:$($Resolved.TestExecutable)")
if ($env:OS -eq 'Windows_NT') {
    Stage-AlicornSdlRuntime -Odin $Odin -Executable $Resolved.TestExecutable
    if (Test-AlicornWgpuShared -Arguments $Arguments) {
        Stage-AlicornWgpuRuntime -Odin $Odin -Executable $Resolved.TestExecutable
    }
}
& $Odin @CompilerArgs
exit $LASTEXITCODE
