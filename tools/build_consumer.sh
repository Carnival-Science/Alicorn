#!/bin/sh
set -eu

usage() {
	cat >&2 <<'EOF'
Usage: sh tools/build_consumer.sh --app DIRECTORY [--odin PATH] [--output FILE] [--webgpu]

Build an external Odin application against this Alicorn source distribution.
The output defaults to APP/build/<app-name>.
EOF
}

APP=
OUTPUT=
ODIN_ARG=
WEBGPU=0
while [ "$#" -gt 0 ]; do
	case "$1" in
		--app)
			[ "$#" -ge 2 ] || { usage; exit 2; }
			APP=$2
			shift 2
			;;
		--output)
			[ "$#" -ge 2 ] || { usage; exit 2; }
			OUTPUT=$2
			shift 2
			;;
		--odin)
			[ "$#" -ge 2 ] || { usage; exit 2; }
			ODIN_ARG=$2
			shift 2
			;;
		--webgpu)
			WEBGPU=1
			shift
			;;
		-h|--help)
			usage
			exit 0
			;;
		*)
			echo "Unknown argument: $1" >&2
			usage
			exit 2
			;;
	esac
done

[ -n "$APP" ] || { usage; exit 2; }
case "$APP" in
	/*) ;;
	*) APP=$PWD/$APP ;;
esac
[ -d "$APP" ] || { echo "Application directory not found: $APP" >&2; exit 1; }
[ -f "$APP/main.odin" ] || { echo "Application must contain main.odin: $APP" >&2; exit 1; }
APP=$(CDPATH='' cd -- "$APP" && pwd -P)

SCRIPT_DIR=$(CDPATH='' cd -- "$(dirname -- "$0")" && pwd -P)
ALICORN_ROOT=$(CDPATH='' cd -- "$SCRIPT_DIR/.." && pwd -P)
REPO_ROOT=$ALICORN_ROOT
export REPO_ROOT
# The ordinary SDL_GPU application does not need Odin's optional wgpu-native
# library. WebGPU applications should opt into their documented toolchain.
if [ "$WEBGPU" -eq 0 ]; then
	ALICORN_DARWIN_STATIC_WGPU=1
	export ALICORN_DARWIN_STATIC_WGPU
else
	unset ALICORN_DARWIN_STATIC_WGPU
fi
. "$SCRIPT_DIR/common.sh"
ODIN=$(alicorn_resolve_odin "$ODIN_ARG")

if [ -z "$OUTPUT" ]; then
	app_name=$(basename -- "$APP")
	OUTPUT=$APP/build/$app_name
fi
case "$OUTPUT" in
	/*) ;;
	*) OUTPUT=$PWD/$OUTPUT ;;
esac
mkdir -p "$(dirname -- "$OUTPUT")"

ACCESSKIT_LINK_FLAGS=$(alicorn_accesskit_linker_flags)
alicorn_odin_with_linker_flags "$ODIN" "$ACCESSKIT_LINK_FLAGS" \
	build "$APP" "-collection:alicorn=$ALICORN_ROOT" "-out:$OUTPUT"
