#!/bin/sh
set -eu
cd -- "$(dirname -- "$0")"
odin_executable=${ALICORN_ODIN:-odin}
odin_root=$("$odin_executable" root)
alicorn=vendor/alicorn
output=build/web
mkdir -p "$output"
"$odin_executable" build . "-collection:alicorn=$alicorn" -target:js_wasm32 -o:size \
    "-out:$output/app.wasm" -extra-linker-flags:--export-table
cp web/index.html "$output/index.html"
cp "$odin_root/core/sys/wasm/js/odin.js" "$output/odin.js"
cp "$odin_root/vendor/wgpu/wgpu.js" "$output/wgpu.js"
node "$alicorn/tools/patch_odin_wgpu_js.js" "$output/wgpu.js"
cp "$alicorn/host/web/demand_scheduler.js" "$output/alicorn_demand_scheduler.js"
cp "$alicorn/host/web/accessibility_dom.js" "$output/alicorn_accessibility_dom.js"
cp "$alicorn/host/web/webgpu_ui_host.js" "$output/alicorn_webgpu_host.js"
printf 'Built %s/app.wasm\n' "$output"
