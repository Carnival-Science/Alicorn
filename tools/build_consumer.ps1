[CmdletBinding()]
param(
    [Parameter(Mandatory)][string]$App,
    [string]$Output,
    [string]$Odin,
    [switch]$WebGPU,
    [ValidateSet('WebGPU', 'SDL_GPU')][string]$Renderer = 'WebGPU'
)

$ErrorActionPreference = 'Stop'
$App = (Resolve-Path -LiteralPath $App).Path
if (-not (Test-Path -LiteralPath (Join-Path $App 'main.odin') -PathType Leaf)) {
    throw "Application must contain main.odin: '$App'."
}
$BuildParameters = @{
    Target = $App
    Output = $Output
    Odin = $Odin
    WebGPU = $WebGPU
    Renderer = $Renderer
}
& (Join-Path $PSScriptRoot 'build.ps1') @BuildParameters
exit $LASTEXITCODE
