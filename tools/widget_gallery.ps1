param(
	[string]$Odin,
	[string]$AliKitRoot,
	[ValidateSet('WebGPU', 'SDL_GPU')][string]$Renderer = 'WebGPU'
)

$ErrorActionPreference = 'Stop'
. "$PSScriptRoot\common.ps1"
$Odin = Resolve-AlicornOdin -Requested $Odin
$RepoRoot = (Resolve-Path -LiteralPath (Join-Path $PSScriptRoot '..')).Path
$OutDir = Join-Path $RepoRoot 'out'
$Executable = Join-Path $OutDir 'alicorn_widget_gallery.exe'

New-Item -ItemType Directory -Force -Path $OutDir | Out-Null
Push-Location $RepoRoot
try {
	$AccessKit = Get-AlicornAccessKit
	$AliKit = Resolve-AliKitRoot -Requested $AliKitRoot -RepoRoot $RepoRoot
	$RendererArguments = Get-AlicornRendererArguments -Renderer $Renderer
	& $Odin build examples\08_control_gallery "-collection:alicorn=$RepoRoot" "-collection:alikit=$AliKit" @($AccessKit.CompilerArguments) @RendererArguments "-out:$Executable"
	if ($LASTEXITCODE -ne 0) { exit $LASTEXITCODE }

	Stage-AlicornSdlRuntime -Odin $Odin -Executable $Executable
	if (Test-AlicornWgpuShared -Arguments $RendererArguments -Renderer $Renderer) {
		Stage-AlicornWgpuRuntime -Odin $Odin -Executable $Executable
	}

	& $Executable
	exit $LASTEXITCODE
}
finally {
	Pop-Location
}
