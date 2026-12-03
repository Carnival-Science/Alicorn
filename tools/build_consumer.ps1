[CmdletBinding()]
param(
    [Parameter(Mandatory)][string]$App,
    [string]$Output,
    [string]$Odin
)

$ErrorActionPreference = 'Stop'
$ScriptDir = $PSScriptRoot
$AlicornRoot = (Resolve-Path -LiteralPath (Join-Path $ScriptDir '..')).Path
. (Join-Path $ScriptDir 'common.ps1')
$Odin = Resolve-AlicornOdin -Requested $Odin
$App = (Resolve-Path -LiteralPath $App).Path
if (-not (Test-Path -LiteralPath (Join-Path $App 'main.odin') -PathType Leaf)) {
    throw "Application must contain main.odin: '$App'."
}
if ([string]::IsNullOrWhiteSpace($Output)) {
    $Output = Join-Path $App ('build\' + (Split-Path -Leaf $App) + '.exe')
}
$Output = [IO.Path]::GetFullPath($Output)
if ([IO.Path]::GetExtension($Output) -ine '.exe') { $Output += '.exe' }
New-Item -ItemType Directory -Force -Path (Split-Path -Parent $Output) | Out-Null

$AccessKit = Get-AlicornAccessKit
& $Odin build $App "-collection:alicorn=$AlicornRoot" @($AccessKit.CompilerArguments) "-out:$Output"
if ($LASTEXITCODE -ne 0) { exit $LASTEXITCODE }

$OdinRoot = Split-Path -Parent $Odin
$SDL3 = Join-Path $OdinRoot 'vendor\sdl3\SDL3.dll'
if (-not (Test-Path -LiteralPath $SDL3 -PathType Leaf)) {
    throw "SDL3.dll not found at '$SDL3'. Use an Odin distribution that includes vendor/sdl3."
}
if ((Get-Item -LiteralPath $SDL3).Length -lt 100000) {
    throw "SDL3.dll at '$SDL3' appears to be a Git LFS pointer. Run 'git lfs pull' in the Odin checkout."
}
Copy-Item -LiteralPath $SDL3 -Destination (Join-Path (Split-Path -Parent $Output) 'SDL3.dll') -Force
Write-Host "Built external application: $Output"
