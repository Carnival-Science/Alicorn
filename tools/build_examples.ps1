param(
    [string]$Odin,
    [string]$AliKitRoot,
    [ValidateSet('WebGPU', 'SDL_GPU')][string]$Renderer = 'WebGPU'
)

$ErrorActionPreference = 'Stop'
. "$PSScriptRoot\common.ps1"
$Odin = Resolve-AlicornOdin -Requested $Odin
$RepoRoot = (Resolve-Path -LiteralPath (Join-Path $PSScriptRoot '..')).Path
$ExampleRoot = Join-Path $RepoRoot 'examples'
$OutputRoot = Join-Path $RepoRoot 'out\examples'
New-Item -ItemType Directory -Force -Path $OutputRoot | Out-Null
$AccessKit = Get-AlicornAccessKit
$AliKit = Resolve-AliKitRoot -Requested $AliKitRoot -RepoRoot $RepoRoot
$RendererArguments = Get-AlicornRendererArguments -Renderer $Renderer
$WgpuShared = Test-AlicornWgpuShared -Arguments $RendererArguments -Renderer $Renderer

Push-Location $RepoRoot
try {
	$Examples = Get-ChildItem -LiteralPath $ExampleRoot -Directory |
		Where-Object { Test-Path -LiteralPath (Join-Path $_.FullName 'main.odin') } |
		Sort-Object -Property Name
	foreach ($Example in $Examples) {
		$Output = Join-Path $OutputRoot ($Example.Name + '.exe')
		Write-Host "Building example $($Example.Name)"
		$ExampleArguments = @($RendererArguments)
		if ($Example.Name -eq '08_control_gallery' -or $Example.Name -eq '19_browser_alikit_showcase') {
			$ExampleArguments += "-collection:alikit=$AliKit"
		}
		& $Odin build (Join-Path 'examples' $Example.Name) "-collection:alicorn=$RepoRoot" @($AccessKit.CompilerArguments) @ExampleArguments "-out:$Output"
		if ($LASTEXITCODE -ne 0) { throw "Example build failed: $($Example.Name) (exit $LASTEXITCODE)" }
	}
	Stage-AlicornSdlRuntime -Odin $Odin -Executable (Join-Path $OutputRoot 'example.exe')
	if ($WgpuShared) {
		Stage-AlicornWgpuRuntime -Odin $Odin -Executable (Join-Path $OutputRoot 'example.exe')
	}
}
finally {
	Pop-Location
}
