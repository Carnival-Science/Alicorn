#!/bin/sh

set -eu

SCRIPT_DIR=$(CDPATH='' cd -- "$(dirname -- "$0")" && pwd -P)
REPO_ROOT=$(CDPATH='' cd -- "$SCRIPT_DIR/../.." && pwd -P)
. "$REPO_ROOT/tools/common.sh"

ODIN_ARG=
ALIKIT_ROOT_ARG=
while [ "$#" -gt 0 ]; do
	case "$1" in
		--odin)
			[ "$#" -ge 2 ] || { echo "Usage: $0 [--odin PATH] [--alikit-root PATH]" >&2; exit 2; }
			ODIN_ARG=$2
			shift 2
			;;
		--alikit-root)
			[ "$#" -ge 2 ] || { echo "Usage: $0 [--odin PATH] [--alikit-root PATH]" >&2; exit 2; }
			ALIKIT_ROOT_ARG=$2
			shift 2
			;;
		*) echo "Usage: $0 [--odin PATH] [--alikit-root PATH]" >&2; exit 2 ;;
	 esac
done

ODIN=$(alicorn_resolve_odin "$ODIN_ARG")
ODIN_ROOT=$("$ODIN" root)
if [ -x "$ODIN_ROOT/bin/wasm-ld.exe" ]; then
	PATH=$ODIN_ROOT/bin:$PATH
	export PATH
elif [ -x "$ODIN_ROOT/bin/wasm-ld" ]; then
	PATH=$ODIN_ROOT/bin:$PATH
	export PATH
fi
command -v wasm-ld >/dev/null 2>&1 || {
	echo 'The js_wasm32 build requires wasm-ld on PATH.' >&2
	exit 1
}
ALIKIT_ROOT=$(alicorn_resolve_alikit_root "$ALIKIT_ROOT_ARG" "$REPO_ROOT")

cd "$SCRIPT_DIR"
mkdir -p out/web
STAGED_ALIKIT=$SCRIPT_DIR/out/web/alikit-source
case "$STAGED_ALIKIT" in
	"$SCRIPT_DIR"/out/web/*) rm -rf "$STAGED_ALIKIT" ;;
	*) echo "Refusing to stage AliKit outside generated browser output: $STAGED_ALIKIT" >&2; exit 1 ;;
esac
for package in dialog notices progress radio_group segmented selection theme_contract; do
	source=$ALIKIT_ROOT/$package
	[ -d "$source" ] || { echo "Locked AliKit package source is missing: $source" >&2; exit 1; }
	mkdir -p "$STAGED_ALIKIT/$package"
	find "$source" -maxdepth 1 -type f -name '*.odin' ! -name '*_test.odin' \
		-exec cp {} "$STAGED_ALIKIT/$package/" \;
done
"$ODIN" build . -collection:alicorn=../.. "-collection:alikit=$STAGED_ALIKIT" \
	-target:js_wasm32 -o:size -out:out/web/app.wasm -extra-linker-flags:--export-table
cp web/index.html out/web/index.html
cp "$ODIN_ROOT/core/sys/wasm/js/odin.js" out/web/odin.js
cp "$ODIN_ROOT/vendor/wgpu/wgpu.js" out/web/wgpu.js
node "$REPO_ROOT/tools/patch_odin_wgpu_js.js" out/web/wgpu.js
cp "$REPO_ROOT/host/web/demand_scheduler.js" out/web/alicorn_demand_scheduler.js
cp "$REPO_ROOT/host/web/accessibility_dom.js" out/web/alicorn_accessibility_dom.js
cp "$REPO_ROOT/host/web/webgpu_ui_host.js" out/web/alicorn_webgpu_host.js
printf 'Build complete: %s/out/web/app.wasm\n' "$SCRIPT_DIR"
printf 'Serve %s/out/web and open http://localhost:8093/ in a WebGPU-capable browser.\n' "$SCRIPT_DIR"
