#!/bin/sh
# Focused platform acceptance. Run on a desktop session or under Xvfb on Linux.
set -eu
SCRIPT_DIR=$(CDPATH='' cd -- "$(dirname -- "$0")" && pwd -P)
REPO_ROOT=$(CDPATH='' cd -- "$SCRIPT_DIR/.." && pwd -P)
. "$SCRIPT_DIR/common.sh"
cd "$REPO_ROOT"
ODIN=$(alicorn_resolve_odin "${ALICORN_ODIN:-}")
LINK_FLAGS=$(alicorn_accesskit_linker_flags)
mkdir -p out/overflow-m5b

alicorn_odin_with_linker_flags "$ODIN" "$LINK_FLAGS" \
  build native/rounded_clip_validation_entry "-collection:alicorn=$REPO_ROOT" -out:out/overflow-m5b/rounded_sdl
./out/overflow-m5b/rounded_sdl

alicorn_odin_with_linker_flags "$ODIN" "$LINK_FLAGS" \
  build native/text_specimen_validation_entry "-collection:alicorn=$REPO_ROOT" -out:out/overflow-m5b/text_specimen
./out/overflow-m5b/text_specimen

alicorn_odin_with_linker_flags "$ODIN" "$LINK_FLAGS" \
  test renderer/webgpu "-collection:alicorn=$REPO_ROOT" \
  -define:ODIN_TEST_NAMES=webgpu_renderer.test_rounded_clip_webgpu_pixels,webgpu_renderer.test_color_reference_webgpu_pixels,webgpu_renderer.test_text_specimen_webgpu_pixels -out:out/overflow-m5b/rounded_webgpu

alicorn_odin_with_linker_flags "$ODIN" "$LINK_FLAGS" \
  build native/sdl_gpu_entry "-collection:alicorn=$REPO_ROOT" -out:out/overflow-m5b/native_contract
./out/overflow-m5b/native_contract --text-input-contract-test

alicorn_odin_with_linker_flags "$ODIN" "$LINK_FLAGS" \
  test host/sdl3/input "-collection:alicorn=$REPO_ROOT" -out:out/overflow-m5b/input_tests
alicorn_odin_with_linker_flags "$ODIN" "$LINK_FLAGS" \
  test host/sdl3/accessibility "-collection:alicorn=$REPO_ROOT" -out:out/overflow-m5b/accessibility_tests
alicorn_odin_with_linker_flags "$ODIN" "$LINK_FLAGS" \
  test tests/fixtures/accessibility_contract "-collection:alicorn=$REPO_ROOT" -out:out/overflow-m5b/accessibility_contract
echo 'M5b automated platform checks PASS'
