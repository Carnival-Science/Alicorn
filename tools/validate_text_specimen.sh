#!/bin/sh
# Reads the shared text scene back through SDL_GPU and WebGPU at 100, 125, 150
# and 200%, and the shared color scene through WebGPU. tools/validate_blending
# reads the color scene through SDL_GPU. Needs a GPU, or on Linux a software
# Vulkan driver under Xvfb.
set -eu
SCRIPT_DIR=$(CDPATH='' cd -- "$(dirname -- "$0")" && pwd -P)
REPO_ROOT=$(CDPATH='' cd -- "$SCRIPT_DIR/.." && pwd -P)
. "$SCRIPT_DIR/common.sh"
ODIN_ARG=${ALICORN_ODIN:-}
if [ "${1-}" = '--odin' ]; then
    if [ "$#" -lt 2 ]; then echo "Usage: $0 [--odin PATH]" >&2; exit 2; fi
    ODIN_ARG=$2; shift 2
fi
if [ "$#" -ne 0 ]; then echo "Usage: $0 [--odin PATH]" >&2; exit 2; fi
cd "$REPO_ROOT"
ODIN=$(alicorn_resolve_odin "$ODIN_ARG")
LINK_FLAGS=$(alicorn_accesskit_linker_flags)
mkdir -p out
alicorn_odin_with_linker_flags "$ODIN" "$LINK_FLAGS" \
  build native/text_specimen_validation_entry "-collection:alicorn=$REPO_ROOT" -out:out/alicorn_text_specimen
./out/alicorn_text_specimen
alicorn_odin_with_linker_flags "$ODIN" "$LINK_FLAGS" \
  test renderer/webgpu "-collection:alicorn=$REPO_ROOT" \
  -define:ODIN_TEST_NAMES=webgpu_renderer.test_text_specimen_webgpu_pixels,webgpu_renderer.test_color_reference_webgpu_pixels -out:out/alicorn_text_specimen_webgpu
