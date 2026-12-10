param([string]$Odin)

$ErrorActionPreference = 'Stop'
. "$PSScriptRoot\common.ps1"
$Odin = Resolve-AlicornOdin -Requested $Odin
$RepoRoot = (Resolve-Path -LiteralPath (Join-Path $PSScriptRoot '..')).Path
$Output = Join-Path $RepoRoot 'out\web_ui_package.wasm'
New-Item -ItemType Directory -Force -Path (Split-Path -Parent $Output) | Out-Null

& $Odin build (Join-Path $RepoRoot 'tests\fixtures\web_ui_package') `
	"-collection:alicorn=$RepoRoot" -target:js_wasm32 "-out:$Output"
if ($LASTEXITCODE -ne 0) { exit $LASTEXITCODE }
Write-Host "WASM package-boundary build passed: $Output"

# Issue #305: the browser ui.run lifetime fixture must compile in every variant
# (the unsafe stack_local shape is compiled too; the host rejects it at run time).
foreach ($Variant in @('portable', 'start_init', 'stack_local')) {
	$Lifetime = Join-Path $RepoRoot "out\web_lifetime_check_$Variant.wasm"
	& $Odin build (Join-Path $RepoRoot 'tests\fixtures\web_lifetime') `
		"-collection:alicorn=$RepoRoot" -target:js_wasm32 "-define:LIFETIME_VARIANT=$Variant" "-out:$Lifetime"
	if ($LASTEXITCODE -ne 0) { exit $LASTEXITCODE }
}
Write-Host 'WASM lifetime fixture builds passed (portable, start_init, stack_local).'
