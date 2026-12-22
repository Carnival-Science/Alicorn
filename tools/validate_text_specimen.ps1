param([string]$Odin, [string]$CaptureDirectory, [ValidateSet('all', 'sdl_gpu')][string]$Backend = 'all')
# Reads the shared text scene back through SDL_GPU and WebGPU at 100, 125, 150
# and 200%, and the shared color scene through WebGPU. -CaptureDirectory also
# writes the pictures as PPM files. -Backend sdl_gpu needs no wgpu-native.
$ErrorActionPreference = 'Stop'
. "$PSScriptRoot\common.ps1"
$Odin = Resolve-AlicornOdin -Requested $Odin
$RepoRoot = (Resolve-Path -LiteralPath (Join-Path $PSScriptRoot '..')).Path
Push-Location $RepoRoot
try {
    if ($env:OS -ne 'Windows_NT') { throw 'Use tools/validate_text_specimen.sh on macOS and Linux.' }
    New-Item -ItemType Directory -Force out | Out-Null
    $Captures = ''
    if (-not [string]::IsNullOrWhiteSpace($CaptureDirectory)) {
        $Captures = (New-Item -ItemType Directory -Force $CaptureDirectory).FullName.Replace('\', '/')
    }
    $AccessKit = Get-AlicornAccessKit
    & $Odin build native\text_specimen_validation_entry "-collection:alicorn=$RepoRoot" @($AccessKit.CompilerArguments) -out:out\alicorn_text_specimen.exe
    if ($LASTEXITCODE -ne 0) { exit $LASTEXITCODE }
    $SDL3 = Join-Path (Split-Path -Parent $Odin) 'vendor\sdl3\SDL3.dll'
    if (-not (Test-Path -LiteralPath $SDL3 -PathType Leaf) -or (Get-Item -LiteralPath $SDL3).Length -lt 100000) { throw "Valid SDL3.dll not found at '$SDL3'." }
    Copy-Item -LiteralPath $SDL3 -Destination out\SDL3.dll -Force
    if ($Captures) { & .\out\alicorn_text_specimen.exe $Captures } else { & .\out\alicorn_text_specimen.exe }
    if ($LASTEXITCODE -ne 0) { exit $LASTEXITCODE }
    if ($Backend -eq 'sdl_gpu') { exit 0 }
    $CaptureDefine = @()
    if ($Captures) { $CaptureDefine = @("-define:TEXT_SPECIMEN_DIR=`"$Captures`"") }
    & $Odin test renderer\webgpu "-collection:alicorn=$RepoRoot" @($AccessKit.CompilerArguments) `
        -define:ODIN_TEST_NAMES=webgpu_renderer.test_text_specimen_webgpu_pixels,webgpu_renderer.test_color_reference_webgpu_pixels @CaptureDefine -out:out\alicorn_text_specimen_webgpu.exe
    exit $LASTEXITCODE
}
finally { Pop-Location }
