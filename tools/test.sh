#!/bin/sh

set -eu

SCRIPT_DIR=$(CDPATH='' cd -- "$(dirname -- "$0")" && pwd -P)
REPO_ROOT=$(CDPATH='' cd -- "$SCRIPT_DIR/.." && pwd -P)
OUT_DIR=$REPO_ROOT/out

case "${1-}" in
	''|--odin ) ;;
	*) exec bash "$SCRIPT_DIR/test_package.sh" "$@" ;;
esac

if [ ! -f "$REPO_ROOT/tests/main.odin" ]; then
	echo 'The full foundation suite requires the full Alicorn checkout. Pass a package target to run its tests.' >&2
	exit 2
fi

. "$SCRIPT_DIR/common.sh"
ODIN_ARG=
while [ "$#" -gt 0 ]; do
	case "$1" in
		--odin)
			if [ "$#" -lt 2 ]; then echo "Usage: $0 [--odin PATH]" >&2; exit 2; fi
			ODIN_ARG=$2
			shift 2
			;;
		*) echo "Usage: $0 [--odin PATH]" >&2; exit 2 ;;
	esac
done
ODIN=$(alicorn_resolve_odin "$ODIN_ARG")

cd "$REPO_ROOT"
mkdir -p "$OUT_DIR"
ACCESSKIT_LINK_FLAGS=$(alicorn_accesskit_linker_flags)
ACCESSKIT_BINDING_ROOT=$(alicorn_accesskit_binding_root)
# The full foundation suite compiles WebGPU modules, which need the pinned
# vendor libraries; targeted package tests resolve only when they opt in.
alicorn_wgpu_native_resolve "$("$ODIN" root)" >/dev/null
sh "$ACCESSKIT_BINDING_ROOT/tools/check.sh" --odin "$ODIN" --cache-root "$(alicorn_accesskit_cache_root)"

# Odin dev-2026-12 errors when `odin test` has no active @(test) procedures.
# These packages currently contain Windows-only tests, so compile-check their
# package on Unix instead of invoking an empty test runner.
alicorn_test_platform_package() {
	package=$1
	output=$2
	case "$(uname -s)" in
		Darwin|Linux)
			"$ODIN" check "$package" -no-entry-point "-collection:alicorn=$REPO_ROOT"
			;;
		*)
			alicorn_odin_with_linker_flags "$ODIN" "$ACCESSKIT_LINK_FLAGS" \
				test "$package" "-collection:alicorn=$REPO_ROOT" "-out:$output"
			;;
	esac
}

"$ODIN" build tests "-out:$OUT_DIR/alicorn_tests"
"$OUT_DIR/alicorn_tests"
alicorn_odin_with_linker_flags "$ODIN" "$ACCESSKIT_LINK_FLAGS" \
	build native/sdl_gpu_entry "-collection:alicorn=$REPO_ROOT" "-out:$OUT_DIR/alicorn_sdl_gpu"
"$ODIN" test runtime
"$ODIN" test third_party/Runa "-out:$OUT_DIR/alicorn_runa_tests"
"$ODIN" test host/caret_blink "-collection:alicorn=$REPO_ROOT" "-out:$OUT_DIR/alicorn_caret_blink_host_tests"
"$ODIN" test host/fonts "-collection:alicorn=$REPO_ROOT" "-out:$OUT_DIR/alicorn_host_fonts_tests"
alicorn_odin_with_linker_flags "$ODIN" "$ACCESSKIT_LINK_FLAGS" \
	test host/sdl3 "-collection:alicorn=$REPO_ROOT" "-out:$OUT_DIR/alicorn_sdl3_host_tests"
alicorn_odin_with_linker_flags "$ODIN" "$ACCESSKIT_LINK_FLAGS" \
	test host/sdl3/accessibility "-collection:alicorn=$REPO_ROOT" "-out:$OUT_DIR/alicorn_sdl3_accessibility_tests"
alicorn_odin_with_linker_flags "$ODIN" "$ACCESSKIT_LINK_FLAGS" \
	test host/sdl3/appearance "-collection:alicorn=$REPO_ROOT" "-out:$OUT_DIR/alicorn_sdl3_appearance_tests"
alicorn_odin_with_linker_flags "$ODIN" "$ACCESSKIT_LINK_FLAGS" \
	test host/sdl3/live_resize "-collection:alicorn=$REPO_ROOT" "-out:$OUT_DIR/alicorn_sdl3_live_resize_tests"
alicorn_test_platform_package host/sdl3/window_frame "$OUT_DIR/alicorn_sdl3_window_frame_tests"
alicorn_odin_with_linker_flags "$ODIN" "$ACCESSKIT_LINK_FLAGS" \
	test host/sdl3/input "-collection:alicorn=$REPO_ROOT" "-out:$OUT_DIR/alicorn_sdl3_input_tests"
alicorn_odin_with_linker_flags "$ODIN" "$ACCESSKIT_LINK_FLAGS" \
	test host/sdl3/clipboard "-collection:alicorn=$REPO_ROOT" "-out:$OUT_DIR/alicorn_sdl3_clipboard_tests"
alicorn_test_platform_package host/sdl3/file_drag "$OUT_DIR/alicorn_sdl3_file_drag_tests"
alicorn_odin_with_linker_flags "$ODIN" "$ACCESSKIT_LINK_FLAGS" \
	test host/sdl3/dialogs "-collection:alicorn=$REPO_ROOT" "-out:$OUT_DIR/alicorn_sdl3_dialog_tests"
alicorn_odin_with_linker_flags "$ODIN" "$ACCESSKIT_LINK_FLAGS" \
	test host/menus "-collection:alicorn=$REPO_ROOT" "-out:$OUT_DIR/alicorn_host_menus_tests"
"$ODIN" test host/bindings "-collection:alicorn=$REPO_ROOT" "-out:$OUT_DIR/alicorn_host_bindings_tests"
# Needs no window. The other tests of this package compare pixels, so the
# validation scripts run them.
alicorn_odin_with_linker_flags "$ODIN" "$ACCESSKIT_LINK_FLAGS" \
	test renderer/webgpu "-collection:alicorn=$REPO_ROOT" \
	-define:ODIN_TEST_NAMES=webgpu_renderer.test_webgpu_presenter_releases_every_handle_after_device_loss,webgpu_renderer.test_webgpu_repeated_device_loss_releases_every_handle \
	"-out:$OUT_DIR/alicorn_webgpu_device_loss_tests"
"$ODIN" test host/web "-collection:alicorn=$REPO_ROOT" "-out:$OUT_DIR/alicorn_web_host_tests"
"$ODIN" test host/diagnostics "-collection:alicorn=$REPO_ROOT" "-out:$OUT_DIR/alicorn_diagnostics_tests"
alicorn_odin_with_linker_flags "$ODIN" "$ACCESSKIT_LINK_FLAGS" \
	test tests/fixtures/accessibility_contract \
	"-collection:alicorn=$REPO_ROOT" "-out:$OUT_DIR/accessibility_contract_tests"
# Issue #191/#192 research fixture: a userland dependency ledger beside the
# public region API. It adds no runtime API; its tests are the correctness
# oracle for the recorded GO/NO-GO.
"$ODIN" test tests/fixtures/observed_regions "-collection:alicorn=$REPO_ROOT" \
	"-out:$OUT_DIR/observed_regions_tests"
# Issue #347: Kit, independent components and an application with looks of their own.
alicorn_odin_with_linker_flags "$ODIN" "$ACCESSKIT_LINK_FLAGS" \
	test tests/fixtures/button_looks "-collection:alicorn=$REPO_ROOT" "-out:$OUT_DIR/button_looks_tests"
# What ui.canvas draws, measured against exact coverage. Optimized, or the
# reference it computes takes minutes.
alicorn_odin_with_linker_flags "$ODIN" "$ACCESSKIT_LINK_FLAGS" \
	test tests/fixtures/canvas_quality "-collection:alicorn=$REPO_ROOT" -o:speed "-out:$OUT_DIR/canvas_quality_tests"
alicorn_odin_with_linker_flags "$ODIN" "$ACCESSKIT_LINK_FLAGS" \
	test ui "-collection:alicorn=$REPO_ROOT" -define:ALICORN_VERIFY_SKIPPED_FRAMES=true "-out:$OUT_DIR/alicorn_ui_tests"
for example in 02_form 18_composable_select_parts 20_responsive_overlays 22_state_and_reuse 23_equalizer; do
	alicorn_odin_with_linker_flags "$ODIN" "$ACCESSKIT_LINK_FLAGS" \
		test "examples/$example" "-collection:alicorn=$REPO_ROOT" "-out:$OUT_DIR/alicorn_${example}_tests"
done
alicorn_odin_with_linker_flags "$ODIN" "$ACCESSKIT_LINK_FLAGS" \
	test examples/08_control_gallery "-collection:alicorn=$REPO_ROOT" \
	 "-out:$OUT_DIR/alicorn_gallery_tests"
# The stale check is on; a test that counts descriptions, or is stale on
# purpose, turns it off where it opens its handle.
alicorn_odin_with_linker_flags "$ODIN" "$ACCESSKIT_LINK_FLAGS" \
	test testui "-collection:alicorn=$REPO_ROOT" -define:ALICORN_VERIFY_SKIPPED_FRAMES=true "-out:$OUT_DIR/alicorn_testui_tests"
# The ideal consumer programs the application API is designed against. Each is a
# complete program and its headless test.
for program in tests/ideal/*; do
	alicorn_odin_with_linker_flags "$ODIN" "$ACCESSKIT_LINK_FLAGS" \
		test "$program" "-collection:alicorn=$REPO_ROOT" "-out:$OUT_DIR/alicorn_ideal_$(basename "$program")_tests"
done
# Type-check every fixture program. Only tools/check.sh builds them all, so an
# API change would otherwise pass here and fail in CI. The plugin host is Win32.
ACCESSKIT_C_ROOT=$(alicorn_accesskit_library_directory)
for fixture in tests/fixtures/*/main.odin; do
	case "$fixture" in */plugin_host/*) continue ;; esac
	dirname "$fixture"
done | xargs -P 4 -I FIXTURE "$ODIN" check FIXTURE "-collection:alicorn=$REPO_ROOT" \
	"-collection:accesskit=$ACCESSKIT_BINDING_ROOT" "-collection:accesskit_c=$ACCESSKIT_C_ROOT"
# Issue #305: the browser lifetime fixture source also builds natively, where
# ui.run blocks and the portable shape stays valid (native positive control).
alicorn_odin_with_linker_flags "$ODIN" "$ACCESSKIT_LINK_FLAGS" \
	build tests/fixtures/web_lifetime "-collection:alicorn=$REPO_ROOT" "-out:$OUT_DIR/web_lifetime_native"
# Issue #303: a reusable component maintained from outside the repository
# through public packages only.
sh "$SCRIPT_DIR/test_composition_consumer.sh" --odin "$ODIN"
# The build contract that other build systems read, used the way they use it.
python3 "$SCRIPT_DIR/test_build_config.py" --odin "$ODIN"
# The deterministic wgpu-native distribution pin, capability gate and generator.
python3 "$SCRIPT_DIR/test_wgpu_native_distribution.py"
"$ODIN" test theme
"$ODIN" test renderer/cpu "-out:$OUT_DIR/alicorn_cpu_renderer_tests"
"$ODIN" build tools/theme "-out:$OUT_DIR/alicorn_theme"
"$OUT_DIR/alicorn_theme" check theme/testdata/minimal.json
"$OUT_DIR/alicorn_theme" check theme/testdata/extends_base.json
mkdir -p "$OUT_DIR/theme_codegen_smoke"
"$OUT_DIR/alicorn_theme" compile theme/testdata/minimal.json \
    --output "$OUT_DIR/theme_codegen_smoke/generated.odin" \
    --symbol TEST_THEME --runtime-import ../../runtime
"$ODIN" check "$OUT_DIR/theme_codegen_smoke" -no-entry-point
"$OUT_DIR/alicorn_theme" explain theme/testdata/minimal.json color.primary
if "$OUT_DIR/alicorn_theme" check theme/testdata/invalid.json; then
    echo 'theme CLI accepted an unsupported length unit' >&2
    exit 1
fi
alicorn_odin_with_linker_flags "$ODIN" "$ACCESSKIT_LINK_FLAGS" \
	test native/sdl_gpu "-collection:alicorn=$REPO_ROOT" "-out:$OUT_DIR/alicorn_native_tests"
alicorn_odin_with_linker_flags "$ODIN" "$ACCESSKIT_LINK_FLAGS" \
	test native/scroll_capture_tests "-collection:alicorn=$REPO_ROOT" "-out:$OUT_DIR/alicorn_scroll_capture_tests"
"$OUT_DIR/alicorn_sdl_gpu" --text-input-contract-test
"$OUT_DIR/alicorn_sdl_gpu" --menu-rebind-contract-test
sh "$SCRIPT_DIR/test_restoration.sh" "$ODIN"
sh "$REPO_ROOT/kit/tools/test.sh" --odin "$ODIN"
