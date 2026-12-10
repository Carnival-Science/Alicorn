param(
	[string]$Odin = '',
	[ValidateSet('portable', 'start_init', 'stack_local')][string]$Variant = 'portable',
	[string]$Out = ''
)
# Build the browser application-lifetime fixture (#305) into out\web_lifetime\<variant>.
$ErrorActionPreference = 'Stop'
$root = (Resolve-Path -LiteralPath (Join-Path $PSScriptRoot '..\..\..')).Path
. (Join-Path $root 'tools\common.ps1')
$Odin = Resolve-AlicornOdin -Requested $Odin
$odinRoot = (& $Odin root | Out-String).Trim()
if ($LASTEXITCODE -ne 0 -or -not (Test-Path -LiteralPath $odinRoot -PathType Container)) {
	throw "Could not resolve Odin SDK root from '$Odin'."
}
if (-not $Out) { $Out = Join-Path $root "out\web_lifetime\$Variant" }
New-Item -ItemType Directory -Force -Path $Out | Out-Null
& $Odin build $PSScriptRoot "-collection:alicorn=$root" -target:js_wasm32 -o:size `
	"-define:LIFETIME_VARIANT=$Variant" "-out:$Out\app.wasm" -extra-linker-flags:--export-table
if ($LASTEXITCODE -ne 0) { throw "Lifetime fixture ($Variant) build failed: $LASTEXITCODE" }
Copy-Item (Join-Path $PSScriptRoot 'index.html') (Join-Path $Out 'index.html') -Force
Copy-Item (Join-Path $PSScriptRoot 'scenario.js') (Join-Path $Out 'scenario.js') -Force
Copy-Item (Join-Path $odinRoot 'core\sys\wasm\js\odin.js') (Join-Path $Out 'odin.js') -Force
Copy-Item (Join-Path $odinRoot 'vendor\wgpu\wgpu.js') (Join-Path $Out 'wgpu.js') -Force
& node (Join-Path $root 'tools\patch_odin_wgpu_js.js') (Join-Path $Out 'wgpu.js')
if ($LASTEXITCODE -ne 0) { throw "Patching the browser WGPU callback bridge failed: $LASTEXITCODE" }
Copy-Item (Join-Path $root 'host\web\demand_scheduler.js') (Join-Path $Out 'alicorn_demand_scheduler.js') -Force
Copy-Item (Join-Path $root 'host\web\accessibility_dom.js') (Join-Path $Out 'alicorn_accessibility_dom.js') -Force
Copy-Item (Join-Path $root 'host\web\webgpu_ui_host.js') (Join-Path $Out 'alicorn_webgpu_host.js') -Force
Write-Host "Lifetime fixture ($Variant): $Out"
