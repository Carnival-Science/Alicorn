param([string]$Odin='C:\odin\odin.exe')

$ErrorActionPreference = 'Stop'
$ExampleRoot = $PSScriptRoot
$RepoRoot = (Resolve-Path -LiteralPath (Join-Path $ExampleRoot '..\..')).Path
. (Join-Path $RepoRoot 'tools\common.ps1')
$Odin = Resolve-AlicornOdin -Requested $Odin
$OdinRoot = (& $Odin root | Out-String).Trim()
if ($LASTEXITCODE -ne 0 -or -not $OdinRoot -or -not (Test-Path -LiteralPath $OdinRoot -PathType Container)) {
	throw "Could not resolve Odin SDK root from '$Odin'."
}
$WasmLinkerDirectory = Join-Path $OdinRoot 'bin'
if ((Test-Path -LiteralPath (Join-Path $WasmLinkerDirectory 'wasm-ld.exe')) -and
	-not (($env:PATH -split ';') -contains $WasmLinkerDirectory)) {
	$env:PATH = "$WasmLinkerDirectory;$env:PATH"
}
if ($null -eq (Get-Command wasm-ld -ErrorAction SilentlyContinue)) {
	throw 'The js_wasm32 build requires wasm-ld on PATH.'
}

$WebOut = Join-Path $ExampleRoot 'out\web'
New-Item -ItemType Directory -Force -Path $WebOut | Out-Null
Push-Location $ExampleRoot
try {
	& $Odin build . -collection:alicorn=../.. `
		-target:js_wasm32 -o:size -out:out\web\app.wasm -extra-linker-flags:--export-table
	if ($LASTEXITCODE -ne 0) { throw "Browser AliKit WebGPU build failed: $LASTEXITCODE" }
	Copy-Item web\index.html out\web\index.html -Force
	Copy-Item (Join-Path $OdinRoot 'core\sys\wasm\js\odin.js') out\web\odin.js -Force
	Copy-Item (Join-Path $OdinRoot 'vendor\wgpu\wgpu.js') out\web\wgpu.js -Force
	& node (Join-Path $RepoRoot 'tools\patch_odin_wgpu_js.js') (Join-Path $WebOut 'wgpu.js')
	if ($LASTEXITCODE -ne 0) { throw "Patching the browser WGPU callback bridge failed: $LASTEXITCODE" }
	Copy-Item (Join-Path $RepoRoot 'host\web\demand_scheduler.js') (Join-Path $WebOut 'alicorn_demand_scheduler.js') -Force
	Copy-Item (Join-Path $RepoRoot 'host\web\accessibility_dom.js') (Join-Path $WebOut 'alicorn_accessibility_dom.js') -Force
	Copy-Item (Join-Path $RepoRoot 'host\web\webgpu_ui_host.js') (Join-Path $WebOut 'alicorn_webgpu_host.js') -Force
	Write-Host "Build complete: $ExampleRoot\out\web\app.wasm"
	Write-Host "Serve $WebOut and open http://localhost:8093/ in a WebGPU-capable browser."
} finally { Pop-Location }
