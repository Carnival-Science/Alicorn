#!/bin/sh

set -eu

SCRIPT_DIR=$(CDPATH='' cd -- "$(dirname -- "$0")" && pwd -P)
REPO_ROOT=$(CDPATH='' cd -- "$SCRIPT_DIR/vendor/alicorn" && pwd -P)
. "$REPO_ROOT/tools/common.sh"

ODIN_ARG=
if [ "${1-}" = '--odin' ]; then
	if [ "$#" -ne 2 ]; then
		echo "Usage: $0 [--odin PATH]" >&2
		exit 2
	fi
	ODIN_ARG=$2
	shift 2
fi
if [ "$#" -ne 0 ]; then
	echo "Usage: $0 [--odin PATH]" >&2
	exit 2
fi
ODIN=$(alicorn_resolve_odin "$ODIN_ARG")
ODIN_ROOT=$("$ODIN" root)

find_node() (
	set -f
	IFS=:
	for directory in $PATH; do
		candidate=${directory:-.}/node
		if [ -x "$candidate" ] && "$candidate" --version >/dev/null 2>&1; then
			printf '%s\n' "$candidate"
			exit 0
		fi
	done
	echo 'Node.js is required. Set NODE to an installed executable.' >&2
	exit 1
)
NODE=${NODE:-$(find_node)}

cd "$SCRIPT_DIR"
mkdir -p build/web
"$ODIN" build . "-collection:alicorn=$REPO_ROOT" -target:js_wasm32 -o:size \
	-out:build/web/app.wasm -extra-linker-flags:--export-table
cp web/index.html build/web/index.html
cp "$ODIN_ROOT/core/sys/wasm/js/odin.js" build/web/odin.js
cp "$ODIN_ROOT/vendor/wgpu/wgpu.js" build/web/wgpu.js
"$NODE" "$REPO_ROOT/tools/patch_odin_wgpu_js.js" build/web/wgpu.js
cp "$REPO_ROOT/host/web/demand_scheduler.js" build/web/alicorn_demand_scheduler.js
cp "$REPO_ROOT/host/web/accessibility_dom.js" build/web/alicorn_accessibility_dom.js
cp "$REPO_ROOT/host/web/webgpu_ui_host.js" build/web/alicorn_webgpu_host.js
printf 'Build complete: %s/build/web/app.wasm\n' "$SCRIPT_DIR"
printf 'Serve %s/build/web and open index.html in a WebGPU-capable browser.\n' "$SCRIPT_DIR"
