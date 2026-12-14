#!/bin/sh
set -eu
cd -- "$(dirname -- "$0")"
alicorn_root="$PWD/vendor/alicorn"
. "$alicorn_root/tools/common.sh"

odin_exe=$(alicorn_resolve_odin "")
odin_root=$("$odin_exe" root)
output=build/web
mkdir -p "$output"
"$odin_exe" build . "-collection:alicorn=$alicorn_root" -target:js_wasm32 -o:size \
    "-out:$output/app.wasm" -extra-linker-flags:--export-table
cp web/index.html "$output/index.html"
cp "$odin_root/core/sys/wasm/js/odin.js" "$output/odin.js"
cp "$odin_root/vendor/wgpu/wgpu.js" "$output/wgpu.js"
"${NODE:-node}" "$alicorn_root/tools/patch_odin_wgpu_js.js" "$output/wgpu.js"
cp "$alicorn_root/host/web/demand_scheduler.js" "$output/alicorn_demand_scheduler.js"
cp "$alicorn_root/host/web/accessibility_dom.js" "$output/alicorn_accessibility_dom.js"
cp "$alicorn_root/host/web/webgpu_ui_host.js" "$output/alicorn_webgpu_host.js"
printf 'Serve %s over localhost.\n' "$output"
