param(
    [Parameter(Position=0)][string]$Target,
    [string]$Odin,
    [string]$Output,
    [switch]$File,
    [switch]$Release,
    [switch]$WebGPU,
    [ValidateSet('WebGPU', 'SDL_GPU')][string]$Renderer = 'WebGPU',
    [string]$AliKitRoot,
    [string[]]$OdinArgs = @(),
    [string[]]$AppArgs = @()
)

$ErrorActionPreference = 'Stop'
if ([string]::IsNullOrWhiteSpace($Target)) { throw 'Usage: .\tools\run.ps1 TARGET [-AppArgs @(...)]' }
. "$PSScriptRoot\app_tools.ps1"
$AlicornRoot = (Resolve-Path -LiteralPath (Join-Path $PSScriptRoot '..')).Path
$Resolved = Resolve-AlicornAppTarget -Target $Target -File:$File -Output $Output -AlicornRoot $AlicornRoot
$BuildParameters = @{
    Target = $Target
    Odin = $Odin
    Output = $Output
    File = $File
    Release = $Release
    WebGPU = $WebGPU
    Renderer = $Renderer
    AliKitRoot = $AliKitRoot
    OdinArgs = @($OdinArgs)
}
& (Join-Path $PSScriptRoot 'build.ps1') @BuildParameters
if ($LASTEXITCODE -ne 0) { exit $LASTEXITCODE }
Push-Location -LiteralPath $Resolved.PackageRoot
try {
    & $Resolved.Executable @AppArgs
    exit $LASTEXITCODE
} finally {
    Pop-Location
}
