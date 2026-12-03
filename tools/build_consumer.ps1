[CmdletBinding()]
param(
    [Parameter(Mandatory)][string]$App,
    [string]$Output,
    [string]$Odin,
    [switch]$WebGPU
)

$ErrorActionPreference = 'Stop'
$App = (Resolve-Path -LiteralPath $App).Path
if (-not (Test-Path -LiteralPath (Join-Path $App 'main.odin') -PathType Leaf)) {
    throw "Application must contain main.odin: '$App'."
}
$BuildArgs = @($App)
if ($Output) { $BuildArgs += @('-Output', $Output) }
if ($Odin) { $BuildArgs += @('-Odin', $Odin) }
if ($WebGPU) { $BuildArgs += '-WebGPU' }
& (Join-Path $PSScriptRoot 'build.ps1') @BuildArgs
exit $LASTEXITCODE
