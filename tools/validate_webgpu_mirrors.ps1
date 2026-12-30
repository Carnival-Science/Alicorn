param([string]$Odin)

# Real-GPU WebGPU validation mirrors for the SDL_GPU-only suites named by the
# #212 removal gate: the 348-case blend matrix, retained-effects Gaussian and
# cache/budget probes, icon atlas readbacks, image readbacks, plus the existing
# shared color, rounded-clip, and text-specimen WebGPU readback mirrors.
$ErrorActionPreference = 'Continue'
. "$PSScriptRoot\common.ps1"
$Odin = Resolve-AlicornOdin -Requested $Odin
$RepoRoot = (Resolve-Path -LiteralPath (Join-Path $PSScriptRoot '..')).Path
Push-Location $RepoRoot
try {
    New-Item -ItemType Directory -Force out | Out-Null
    $AccessKit = Get-AlicornAccessKit
    $Names = @(
        'webgpu_renderer.test_blend_matrix_webgpu_348_cases',
        'webgpu_renderer.test_effects_webgpu_gaussian_reference_matrix',
        'webgpu_renderer.test_effects_webgpu_cache_invalidation_and_budget',
        'webgpu_renderer.test_icon_webgpu_atlas_validation',
        'webgpu_renderer.test_image_webgpu_validation',
        'webgpu_renderer.test_color_reference_webgpu_pixels',
        'webgpu_renderer.test_rounded_clip_webgpu_pixels',
        'webgpu_renderer.test_text_specimen_webgpu_pixels'
    ) -join ','
    & $Odin test renderer\webgpu "-collection:alicorn=$RepoRoot" @($AccessKit.CompilerArguments) `
        "-define:ODIN_TEST_NAMES=$Names" -define:ODIN_TEST_THREADS=1 `
        -out:out\alicorn_webgpu_mirror_tests.exe
    if ($LASTEXITCODE -ne 0) { exit $LASTEXITCODE }
    exit 0
}
finally { Pop-Location }
