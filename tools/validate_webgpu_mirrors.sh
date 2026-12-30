#!/bin/sh
# Real-GPU WebGPU validation mirrors for the SDL_GPU-only suites named by the
# #212 removal gate: the 348-case blend matrix, retained-effects Gaussian and
# cache/budget probes, icon atlas readbacks, image readbacks, plus the existing
# shared color, rounded-clip, and text-specimen WebGPU readback mirrors.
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
NAMES='webgpu_renderer.test_blend_matrix_webgpu_348_cases,webgpu_renderer.test_effects_webgpu_gaussian_reference_matrix,webgpu_renderer.test_effects_webgpu_cache_invalidation_and_budget,webgpu_renderer.test_icon_webgpu_atlas_validation,webgpu_renderer.test_image_webgpu_validation,webgpu_renderer.test_color_reference_webgpu_pixels,webgpu_renderer.test_rounded_clip_webgpu_pixels,webgpu_renderer.test_text_specimen_webgpu_pixels'
alicorn_odin_with_linker_flags "$ODIN" "$LINK_FLAGS" \
  test renderer/webgpu "-collection:alicorn=$REPO_ROOT" \
  "-define:ODIN_TEST_NAMES=$NAMES" -define:ODIN_TEST_THREADS=1 -out:out/alicorn_webgpu_mirror_tests
