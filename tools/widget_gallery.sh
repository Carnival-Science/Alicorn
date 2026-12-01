#!/bin/sh

set -eu

SCRIPT_DIR=$(CDPATH='' cd -- "$(dirname -- "$0")" && pwd -P)
REPO_ROOT=$(CDPATH='' cd -- "$SCRIPT_DIR/.." && pwd -P)
OUT_DIR=$REPO_ROOT/out

. "$SCRIPT_DIR/common.sh"
ODIN_ARG=
ALIKIT_ROOT_ARG=
while [ "$#" -gt 0 ]; do
	case "$1" in
		--odin)
			if [ "$#" -lt 2 ]; then echo "Usage: $0 [--odin PATH] [--alikit-root PATH]" >&2; exit 2; fi
			ODIN_ARG=$2
			shift 2
			;;
		--alikit-root)
			if [ "$#" -lt 2 ]; then echo "Usage: $0 [--odin PATH] [--alikit-root PATH]" >&2; exit 2; fi
			ALIKIT_ROOT_ARG=$2
			shift 2
			;;
		*) echo "Usage: $0 [--odin PATH] [--alikit-root PATH]" >&2; exit 2 ;;
	esac
done
ODIN=$(alicorn_resolve_odin "$ODIN_ARG")

cd "$REPO_ROOT"
mkdir -p "$OUT_DIR"
ACCESSKIT_LINK_FLAGS=$(alicorn_accesskit_linker_flags)
ALIKIT_ROOT=$(alicorn_resolve_alikit_root "$ALIKIT_ROOT_ARG" "$REPO_ROOT")
alicorn_odin_with_linker_flags "$ODIN" "$ACCESSKIT_LINK_FLAGS" \
	build examples/08_control_gallery "-collection:alicorn=$REPO_ROOT" "-collection:alikit=$ALIKIT_ROOT" "-out:$OUT_DIR/alicorn_widget_gallery"
exec "$OUT_DIR/alicorn_widget_gallery"
