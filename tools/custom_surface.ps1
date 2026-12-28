param(
    [string]$Odin,
    [switch]$Smoke,
    [ValidateSet('WebGPU', 'SDL_GPU')][string]$Renderer = 'WebGPU'
)

$ErrorActionPreference = 'Stop'
. "$PSScriptRoot\common.ps1"
$Odin = Resolve-AlicornOdin -Requested $Odin
$RepoRoot = (Resolve-Path -LiteralPath (Join-Path $PSScriptRoot '..')).Path
$OutDir = Join-Path $RepoRoot 'out'
$Executable = Join-Path $OutDir 'alicorn_custom_surface.exe'

New-Item -ItemType Directory -Force -Path $OutDir | Out-Null
Push-Location $RepoRoot
try {
	$AccessKit = Get-AlicornAccessKit
	$RendererArguments = Get-AlicornRendererArguments -Renderer $Renderer
	& $Odin build examples\04_custom_surface "-collection:alicorn=$RepoRoot" @($AccessKit.CompilerArguments) @RendererArguments "-out:$Executable"
	if ($LASTEXITCODE -ne 0) { exit $LASTEXITCODE }
	Stage-AlicornSdlRuntime -Odin $Odin -Executable $Executable
	if (Test-AlicornWgpuShared -Arguments $RendererArguments -Renderer $Renderer) {
		Stage-AlicornWgpuRuntime -Odin $Odin -Executable $Executable
	}
	if ($Smoke) { & $Executable --smoke } else { & $Executable }
	exit $LASTEXITCODE
}
finally { Pop-Location }
