#!/bin/sh
# Build the browser application-lifetime fixture (#305).
#   sh tests/fixtures/web_lifetime/build.sh [portable|start_init|stack_local] [out-dir]
set -eu
SCRIPT_DIR=$(CDPATH='' cd -- "$(dirname -- "$0")" && pwd -P)
REPO_ROOT=$(CDPATH='' cd -- "$SCRIPT_DIR/../../.." && pwd -P)
. "$REPO_ROOT/tools/common.sh"
VARIANT=${1:-portable}
case "$VARIANT" in portable|start_init|stack_local) ;; *) echo "unknown variant: $VARIANT" >&2; exit 2 ;; esac
OUT=${2:-$REPO_ROOT/out/web_lifetime/$VARIANT}
ODIN=$(alicorn_resolve_odin "")
ODIN_ROOT=$("$ODIN" root)
mkdir -p "$OUT"
"$ODIN" build "$SCRIPT_DIR" "-collection:alicorn=$REPO_ROOT" -target:js_wasm32 -o:size \
	"-define:LIFETIME_VARIANT=$VARIANT" "-out:$OUT/app.wasm" -extra-linker-flags:--export-table
cp "$SCRIPT_DIR/index.html" "$OUT/index.html"
cp "$SCRIPT_DIR/scenario.js" "$OUT/scenario.js"
cp "$ODIN_ROOT/core/sys/wasm/js/odin.js" "$OUT/odin.js"
cp "$ODIN_ROOT/vendor/wgpu/wgpu.js" "$OUT/wgpu.js"
node "$REPO_ROOT/tools/patch_odin_wgpu_js.js" "$OUT/wgpu.js"
cp "$REPO_ROOT/host/web/demand_scheduler.js" "$OUT/alicorn_demand_scheduler.js"
cp "$REPO_ROOT/host/web/accessibility_dom.js" "$OUT/alicorn_accessibility_dom.js"
cp "$REPO_ROOT/host/web/webgpu_ui_host.js" "$OUT/alicorn_webgpu_host.js"
printf 'Lifetime fixture (%s): %s\n' "$VARIANT" "$OUT"
