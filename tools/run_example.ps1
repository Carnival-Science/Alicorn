param(
    [Parameter(Mandatory=$true)]
    [ValidateSet('01_hello', '02_form', '03_async_list', '04_custom_surface', '05_inspector', '06_secondary_windows', '07_simple_appearance', '08_control_gallery', '09_retained_motion', '11_third_party_component', '12_custom_segmented_control', '13_surface_gradients', '14_shape_primitives', '18_composable_select_parts', '19_browser_alikit_showcase', '19_timeline_lab', '20_responsive_overlays', '21_portable_lifetime', '22_state_and_reuse', '23_equalizer')]
    [string]$Example,
    [string]$Odin,
    [string]$AliKitRoot,
    [ValidateSet('WebGPU', 'SDL_GPU')][string]$Renderer = 'WebGPU',
    [switch]$Speed,
    [string[]]$AppArgs = @()
)

$ErrorActionPreference = 'Stop'
. "$PSScriptRoot\common.ps1"
$Odin = Resolve-AlicornOdin -Requested $Odin
$RepoRoot = (Resolve-Path -LiteralPath (Join-Path $PSScriptRoot '..')).Path
$OutputRoot = Join-Path $RepoRoot 'out\examples'
$Executable = Join-Path $OutputRoot ($Example + '.exe')
$AccessKit = Get-AlicornAccessKit
$AliKit = $null
$RendererArguments = Get-AlicornRendererArguments -Renderer $Renderer
$WgpuShared = Test-AlicornWgpuShared -Arguments $RendererArguments -Renderer $Renderer
if ($Example -eq '08_control_gallery' -or $Example -eq '19_browser_alikit_showcase') {
    $AliKit = Resolve-AliKitRoot -Requested $AliKitRoot -RepoRoot $RepoRoot
}

New-Item -ItemType Directory -Force -Path $OutputRoot | Out-Null
Push-Location $RepoRoot
try {
    $BuildArgs = @('build', (Join-Path 'examples' $Example), "-collection:alicorn=$RepoRoot", "-out:$Executable") + @($AccessKit.CompilerArguments) + @($RendererArguments)
    if ($AliKit) { $BuildArgs += "-collection:alikit=$AliKit" }
    # --capture draws the example to a file instead of opening a window.
    if ($AppArgs -contains '--capture') { $BuildArgs += '-define:ALICORN_CAPTURE=true' }
    if ($Speed) { $BuildArgs += '-o:speed' }
    & $Odin @BuildArgs
    if ($LASTEXITCODE -ne 0) { throw "Example build failed: $Example (exit $LASTEXITCODE)" }

    Stage-AlicornSdlRuntime -Odin $Odin -Executable $Executable
    if ($WgpuShared) { Stage-AlicornWgpuRuntime -Odin $Odin -Executable $Executable }

    & $Executable @AppArgs
    exit $LASTEXITCODE
} finally {
    Pop-Location
}
