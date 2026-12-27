#!/bin/sh
# Draws synthetic screens, a minimal app and the Control Gallery to PNG and JSON
# without a window, and leaves them in out/captures. Needs a GPU, or on Linux a
# software Vulkan driver. No display server is used. The gallery needs AliKit; run
# tools/bootstrap_alikit.sh once. ALICORN_CAPTURE_WEBGPU=1 also checks that the
# WebGPU renderer draws the same frame, which needs wgpu-native installed.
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
mkdir -p out/captures
alicorn_odin_with_linker_flags "$ODIN" "$(alicorn_accesskit_linker_flags)" \
  test testui/capture "-collection:alicorn=$REPO_ROOT" -define:CAPTURE_TEST_DIR=out/captures -out:out/alicorn_capture_tests
if [ "${ALICORN_CAPTURE_WEBGPU:-}" = 1 ]; then
  alicorn_odin_with_linker_flags "$ODIN" "$(alicorn_accesskit_linker_flags)" \
    test testui/capture/webgpu "-collection:alicorn=$REPO_ROOT" -define:CAPTURE_TEST_DIR=out/captures -out:out/alicorn_capture_webgpu_tests
fi
alicorn_odin_with_linker_flags "$ODIN" "$(alicorn_accesskit_linker_flags)" \
  build tests/fixtures/capture_app "-collection:alicorn=$REPO_ROOT" -define:ALICORN_CAPTURE=true -out:out/alicorn_capture_app
out/alicorn_capture_app --capture out/captures/app --click "Count: 0" --press Tab
"$SCRIPT_DIR/run_example.sh" --odin "$ODIN" 08_control_gallery \
  --capture out/captures/gallery-dialog --size 900x640 --scale 2 \
  --click Overlays --click "Open confirmation dialog" --press Tab
# The same script draws the same frame.
out/examples/08_control_gallery --capture out/captures/again/gallery-dialog --size 900x640 --scale 2 \
  --click Overlays --click "Open confirmation dialog" --press Tab
cmp out/captures/gallery-dialog.png out/captures/again/gallery-dialog.png
cmp out/captures/gallery-dialog.json out/captures/again/gallery-dialog.json
if out/alicorn_capture_app --capture out/captures/missing --click Nowhere 2> out/captures/missing.txt; then
  echo 'A missing target must fail the capture.' >&2; exit 1
fi
grep -Fq 'cannot click "Nowhere": nothing matches' out/captures/missing.txt
if [ "$(uname -s)" = Linux ]; then
  if VK_ICD_FILENAMES=/dev/null VK_DRIVER_FILES=/dev/null out/alicorn_capture_app --capture out/captures/no-gpu 2> out/captures/no-gpu.txt; then
    echo 'A capture without a graphics driver must fail.' >&2; exit 1
  fi
  grep -Fq 'nothing can be drawn' out/captures/no-gpu.txt
fi
echo "Captures are in out/captures."
