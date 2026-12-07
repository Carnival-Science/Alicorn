#!/bin/sh
# Build the browser text-editing fixture into out/web_text_editing.
set -eu
SCRIPT_DIR=$(CDPATH='' cd -- "$(dirname -- "$0")" && pwd -P)
REPO_ROOT=$(CDPATH='' cd -- "$SCRIPT_DIR/../../.." && pwd -P)
. "$REPO_ROOT/tools/common.sh"
ODIN=$(alicorn_resolve_odin "")
ODIN_ROOT=$("$ODIN" root)
OUT=$REPO_ROOT/out/web_text_editing
mkdir -p "$OUT"
"$ODIN" build "$SCRIPT_DIR" "-collection:alicorn=$REPO_ROOT" -target:js_wasm32 -o:size \
	"-out:$OUT/app.wasm" -extra-linker-flags:--export-table
cp "$SCRIPT_DIR/index.html" "$OUT/index.html"
cp "$ODIN_ROOT/core/sys/wasm/js/odin.js" "$OUT/odin.js"
cp "$ODIN_ROOT/vendor/wgpu/wgpu.js" "$OUT/wgpu.js"
node "$REPO_ROOT/tools/patch_odin_wgpu_js.js" "$OUT/wgpu.js"
cp "$REPO_ROOT/host/web/demand_scheduler.js" "$OUT/alicorn_demand_scheduler.js"
cp "$REPO_ROOT/host/web/accessibility_dom.js" "$OUT/alicorn_accessibility_dom.js"
cp "$REPO_ROOT/host/web/webgpu_ui_host.js" "$OUT/alicorn_webgpu_host.js"
printf 'Web text editing fixture: %s\n' "$OUT"
