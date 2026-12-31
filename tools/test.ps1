param(
    [Parameter(Position=0)][string]$Target,
    [string]$Odin,
    [switch]$File,
    [switch]$WebGPU,
    [ValidateSet('WebGPU', 'SDL_GPU')][string]$Renderer = 'WebGPU',
    [string[]]$OdinArgs = @()
)

$ErrorActionPreference = 'Stop'
. "$PSScriptRoot\common.ps1"
if (-not [string]::IsNullOrWhiteSpace($Target)) {
    $TargetedParameters = @{
        Target = $Target
        Odin = $Odin
        File = $File
        WebGPU = $WebGPU
        Renderer = $Renderer
        OdinArgs = @($OdinArgs)
    }
    & (Join-Path $PSScriptRoot 'test_package.ps1') @TargetedParameters
    exit $LASTEXITCODE
}
$RepoRoot = (Resolve-Path -LiteralPath (Join-Path $PSScriptRoot '..')).Path
if (-not (Test-Path -LiteralPath (Join-Path $RepoRoot 'tests\main.odin') -PathType Leaf)) {
    throw 'The full foundation suite requires the full Alicorn checkout. Pass a package target to run its tests.'
}
$Odin = Resolve-AlicornOdin -Requested $Odin
$RepoRoot = (Resolve-Path -LiteralPath (Join-Path $PSScriptRoot '..')).Path
New-Item -ItemType Directory -Force -Path 'out' | Out-Null
$AccessKit = Get-AlicornAccessKit
$null = Resolve-AlicornWgpuNative -Odin $Odin

& (Join-Path $AccessKit.BindingRoot 'tools\check.ps1') -Odin $Odin -CacheRoot (Join-Path (Get-AlicornCacheRoot) 'accesskit')
if ($LASTEXITCODE -ne 0) { exit $LASTEXITCODE }

& $Odin build tests -out:out\alicorn_tests.exe
if ($LASTEXITCODE -ne 0) { exit $LASTEXITCODE }
& $Odin build native\sdl_gpu_entry "-collection:alicorn=$RepoRoot" @($AccessKit.CompilerArguments) -out:out\alicorn_sdl_gpu.exe
if ($LASTEXITCODE -ne 0) { exit $LASTEXITCODE }

# Native tests and the text-input contract executable link SDL3 even when they
# do not create a window. Stage the runtime DLL as the native smoke runners do.
$OdinRoot = Split-Path -Parent $Odin
$SDL3 = Join-Path $OdinRoot 'vendor\sdl3\SDL3.dll'
if (-not (Test-Path -LiteralPath $SDL3 -PathType Leaf)) {
    throw "SDL3.dll not found at '$SDL3'. Use an Odin distribution that includes vendor/sdl3."
}
if ((Get-Item -LiteralPath $SDL3).Length -lt 100000) {
    throw "SDL3.dll at '$SDL3' appears to be a Git LFS pointer. Run 'git lfs pull' in the Odin checkout."
}
Copy-Item -LiteralPath $SDL3 -Destination 'out\SDL3.dll' -Force
Stage-AlicornWgpuRuntime -Odin $Odin -Executable (Join-Path $RepoRoot 'out\alicorn_tests.exe')

# Keep the native accessibility contract fixture compiling on Windows even
# though it is launched manually for UIA and Narrator/NVDA validation.
$AccessibilityFixture = Join-Path $RepoRoot 'tests\fixtures\accessibility_contract'
$AccessibilityFixtureOutput = Join-Path $RepoRoot 'out\fixtures\accessibility_contract.exe'
New-Item -ItemType Directory -Force -Path (Split-Path -Parent $AccessibilityFixtureOutput) | Out-Null
& $Odin build $AccessibilityFixture "-collection:alicorn=$RepoRoot" `
	@($AccessKit.CompilerArguments) "-define:WGPU_SHARED=true" "-out:$AccessibilityFixtureOutput"
if ($LASTEXITCODE -ne 0) { exit $LASTEXITCODE }
Stage-AlicornWgpuRuntime -Odin $Odin -Executable $AccessibilityFixtureOutput

& $Odin test runtime
if ($LASTEXITCODE -ne 0) { exit $LASTEXITCODE }
& $Odin test third_party\Runa -out:out\alicorn_runa_tests.exe
if ($LASTEXITCODE -ne 0) { exit $LASTEXITCODE }
& $Odin test host\fonts "-collection:alicorn=$RepoRoot" -out:out\alicorn_host_fonts_tests.exe
if ($LASTEXITCODE -ne 0) { exit $LASTEXITCODE }
& $Odin test host\sdl3 "-collection:alicorn=$RepoRoot" "-define:WGPU_SHARED=true" @($AccessKit.CompilerArguments) -out:out\alicorn_sdl3_host_tests.exe
if ($LASTEXITCODE -ne 0) { exit $LASTEXITCODE }
& $Odin test host\sdl3\appearance "-collection:alicorn=$RepoRoot" -out:out\alicorn_sdl3_appearance_tests.exe
if ($LASTEXITCODE -ne 0) { exit $LASTEXITCODE }
& $Odin test host\sdl3\accessibility "-collection:alicorn=$RepoRoot" @($AccessKit.CompilerArguments) -out:out\alicorn_sdl3_accessibility_tests.exe
if ($LASTEXITCODE -ne 0) { exit $LASTEXITCODE }
& $Odin test host\sdl3\live_resize "-collection:alicorn=$RepoRoot" -out:out\alicorn_sdl3_live_resize_tests.exe
if ($LASTEXITCODE -ne 0) { exit $LASTEXITCODE }
& $Odin test host\sdl3\window_frame "-collection:alicorn=$RepoRoot" -out:out\alicorn_sdl3_window_frame_tests.exe
if ($LASTEXITCODE -ne 0) { exit $LASTEXITCODE }
& $Odin test host\sdl3\input "-collection:alicorn=$RepoRoot" -out:out\alicorn_sdl3_input_tests.exe
if ($LASTEXITCODE -ne 0) { exit $LASTEXITCODE }
& $Odin test host\sdl3\clipboard "-collection:alicorn=$RepoRoot" -out:out\alicorn_sdl3_clipboard_tests.exe
if ($LASTEXITCODE -ne 0) { exit $LASTEXITCODE }
& $Odin test host\sdl3\file_drag "-collection:alicorn=$RepoRoot" -out:out\alicorn_sdl3_file_drag_tests.exe
if ($LASTEXITCODE -ne 0) { exit $LASTEXITCODE }
& $Odin test host\sdl3\dialogs "-collection:alicorn=$RepoRoot" @($AccessKit.CompilerArguments) -out:out\alicorn_sdl3_dialog_tests.exe
if ($LASTEXITCODE -ne 0) { exit $LASTEXITCODE }
& $Odin test host\menus "-collection:alicorn=$RepoRoot" @($AccessKit.CompilerArguments) -out:out\alicorn_host_menus_tests.exe
if ($LASTEXITCODE -ne 0) { exit $LASTEXITCODE }
& $Odin test host\bindings "-collection:alicorn=$RepoRoot" -out:out\alicorn_host_bindings_tests.exe
if ($LASTEXITCODE -ne 0) { exit $LASTEXITCODE }
& $Odin test host\plugin "-collection:alicorn=$RepoRoot" -out:out\alicorn_plugin_host_tests.exe
if ($LASTEXITCODE -ne 0) { exit $LASTEXITCODE }
& $Odin test host\plugin\accessibility "-collection:alicorn=$RepoRoot" @($AccessKit.CompilerArguments) -out:out\alicorn_plugin_accessibility_tests.exe
if ($LASTEXITCODE -ne 0) { exit $LASTEXITCODE }
# Needs no window. The other tests of this package compare pixels, so the
# validation scripts run them.
& $Odin test renderer\webgpu "-collection:alicorn=$RepoRoot" `
	"-define:ODIN_TEST_NAMES=webgpu_renderer.test_webgpu_presenter_releases_every_handle_after_device_loss,webgpu_renderer.test_webgpu_repeated_device_loss_releases_every_handle" `
	@($AccessKit.CompilerArguments) -out:out\alicorn_webgpu_device_loss_tests.exe
if ($LASTEXITCODE -ne 0) { exit $LASTEXITCODE }
& $Odin test host\web "-collection:alicorn=$RepoRoot" -out:out\alicorn_web_host_tests.exe
if ($LASTEXITCODE -ne 0) { exit $LASTEXITCODE }
& $Odin test host\diagnostics "-collection:alicorn=$RepoRoot" -out:out\alicorn_diagnostics_tests.exe
if ($LASTEXITCODE -ne 0) { exit $LASTEXITCODE }
& $Odin test tests\fixtures\accessibility_contract "-collection:alicorn=$RepoRoot" `
	"-define:WGPU_SHARED=true" @($AccessKit.CompilerArguments) -out:out\accessibility_contract_tests.exe
if ($LASTEXITCODE -ne 0) { exit $LASTEXITCODE }
# Issue #191/#192 research fixture: userland dependency ledger, no runtime API.
& $Odin test tests\fixtures\observed_regions "-collection:alicorn=$RepoRoot" -out:out\observed_regions_tests.exe
if ($LASTEXITCODE -ne 0) { exit $LASTEXITCODE }
# Issue #347: Kit, independent components and an application with looks of their own.
& $Odin test tests\fixtures\button_looks "-collection:alicorn=$RepoRoot" @($AccessKit.CompilerArguments) -out:out\button_looks_tests.exe
if ($LASTEXITCODE -ne 0) { exit $LASTEXITCODE }
# What ui.canvas draws, measured against exact coverage. Optimized, or the
# reference it computes takes minutes.
& $Odin test tests\fixtures\canvas_quality "-collection:alicorn=$RepoRoot" -o:speed @($AccessKit.CompilerArguments) -out:out\canvas_quality_tests.exe
if ($LASTEXITCODE -ne 0) { exit $LASTEXITCODE }
& $Odin test ui "-collection:alicorn=$RepoRoot" "-define:ALICORN_VERIFY_SKIPPED_FRAMES=true" "-define:WGPU_SHARED=true" @($AccessKit.CompilerArguments) -out:out\alicorn_ui_tests.exe
if ($LASTEXITCODE -ne 0) { exit $LASTEXITCODE }
foreach ($Example in @('02_form', '18_composable_select_parts', '20_responsive_overlays', '22_state_and_reuse', '23_equalizer')) {
    & $Odin test "examples\$Example" "-collection:alicorn=$RepoRoot" "-define:WGPU_SHARED=true" @($AccessKit.CompilerArguments) "-out:out\alicorn_${Example}_tests.exe"
    if ($LASTEXITCODE -ne 0) { exit $LASTEXITCODE }
}
# The ideal consumer programs the application API is designed against.
foreach ($Program in Get-ChildItem -Directory tests\ideal) {
    & $Odin test "tests\ideal\$($Program.Name)" "-collection:alicorn=$RepoRoot" "-define:WGPU_SHARED=true" @($AccessKit.CompilerArguments) "-out:out\alicorn_ideal_$($Program.Name)_tests.exe"
    if ($LASTEXITCODE -ne 0) { exit $LASTEXITCODE }
}
& $Odin test examples\08_control_gallery "-collection:alicorn=$RepoRoot" `
	"-define:WGPU_SHARED=true" @($AccessKit.CompilerArguments) -out:out\alicorn_gallery_tests.exe
if ($LASTEXITCODE -ne 0) { exit $LASTEXITCODE }
& "$PSScriptRoot\check_web_ui_package.ps1" -Odin $Odin
if ($LASTEXITCODE -ne 0) { exit $LASTEXITCODE }
# Type-check every fixture program. Only tools/check.ps1 builds them all, so an
# API change would otherwise pass here and fail in CI.
# odin check rejects linker flags.
$CheckArguments = @($AccessKit.CompilerArguments | Where-Object { $_ -notlike '-extra-linker-flags*' })
foreach ($Fixture in Get-ChildItem -Directory tests\fixtures) {
    if (-not (Test-Path -LiteralPath (Join-Path $Fixture.FullName 'main.odin') -PathType Leaf)) { continue }
    & $Odin check $Fixture.FullName "-collection:alicorn=$RepoRoot" "-define:WGPU_SHARED=true" @CheckArguments
    if ($LASTEXITCODE -ne 0) { throw "Fixture check failed: $($Fixture.Name)" }
}
# Issue #305: the same lifetime fixture source also builds natively, where
# ui.run blocks and the portable shape stays valid (native positive control).
& $Odin build tests\fixtures\web_lifetime "-collection:alicorn=$RepoRoot" `
	"-define:WGPU_SHARED=true" @($AccessKit.CompilerArguments) -out:out\web_lifetime_native.exe
if ($LASTEXITCODE -ne 0) { exit $LASTEXITCODE }
# The stale check is on; a test that counts descriptions, or is stale on
# purpose, turns it off where it opens its handle.
& $Odin test testui "-collection:alicorn=$RepoRoot" "-define:ALICORN_VERIFY_SKIPPED_FRAMES=true" "-define:WGPU_SHARED=true" @($AccessKit.CompilerArguments) -out:out\alicorn_testui_tests.exe
if ($LASTEXITCODE -ne 0) { exit $LASTEXITCODE }
# Issue #303: a reusable component maintained from outside the repository
# through public packages only.
& "$PSScriptRoot\test_composition_consumer.ps1" -Odin $Odin
if ($LASTEXITCODE -ne 0) { exit $LASTEXITCODE }
# The build contract that other build systems read, used the way they use it.
& python "$PSScriptRoot\test_build_config.py" --odin $Odin
if ($LASTEXITCODE -ne 0) { exit $LASTEXITCODE }
# The deterministic wgpu-native distribution pin, capability gate and generator.
& python "$PSScriptRoot\test_wgpu_native_distribution.py"
if ($LASTEXITCODE -ne 0) { exit $LASTEXITCODE }
& $Odin test theme
if ($LASTEXITCODE -ne 0) { exit $LASTEXITCODE }
& $Odin test renderer\cpu -out:out\alicorn_cpu_renderer_tests.exe
if ($LASTEXITCODE -ne 0) { exit $LASTEXITCODE }
& $Odin build tools\theme -out:out\alicorn_theme.exe
if ($LASTEXITCODE -ne 0) { exit $LASTEXITCODE }
& .\out\alicorn_theme.exe check theme\testdata\minimal.json
if ($LASTEXITCODE -ne 0) { exit $LASTEXITCODE }
& .\out\alicorn_theme.exe check theme\testdata\extends_base.json
if ($LASTEXITCODE -ne 0) { exit $LASTEXITCODE }
New-Item -ItemType Directory -Force -Path 'out\theme_codegen_smoke' | Out-Null
& .\out\alicorn_theme.exe compile theme\testdata\minimal.json --output out\theme_codegen_smoke\generated.odin --symbol TEST_THEME --runtime-import ../../runtime
if ($LASTEXITCODE -ne 0) { exit $LASTEXITCODE }
& $Odin check out\theme_codegen_smoke -no-entry-point
if ($LASTEXITCODE -ne 0) { exit $LASTEXITCODE }
& .\out\alicorn_theme.exe explain theme\testdata\minimal.json color.primary
if ($LASTEXITCODE -ne 0) { exit $LASTEXITCODE }
& .\out\alicorn_theme.exe check theme\testdata\invalid.json
if ($LASTEXITCODE -eq 0) { throw "Theme CLI accepted an unsupported length unit." }
& $Odin test native\sdl_gpu "-collection:alicorn=$RepoRoot" @($AccessKit.CompilerArguments) -out:out\alicorn_native_tests.exe
if ($LASTEXITCODE -ne 0) { exit $LASTEXITCODE }
& $Odin test native\scroll_capture_tests "-collection:alicorn=$RepoRoot" @($AccessKit.CompilerArguments) -out:out\alicorn_scroll_capture_tests.exe
if ($LASTEXITCODE -ne 0) { exit $LASTEXITCODE }

& .\out\alicorn_tests.exe
if ($LASTEXITCODE -ne 0) { exit $LASTEXITCODE }
& "$PSScriptRoot\test_restoration.ps1" -Odin $Odin
if ($LASTEXITCODE -ne 0) { exit $LASTEXITCODE }
& "$RepoRoot\kit\tools\test.ps1" -Odin $Odin
if ($LASTEXITCODE -ne 0) { exit $LASTEXITCODE }
& .\out\alicorn_sdl_gpu.exe --text-input-contract-test
if ($LASTEXITCODE -ne 0) { exit $LASTEXITCODE }
& .\out\alicorn_sdl_gpu.exe --menu-rebind-contract-test
exit $LASTEXITCODE
