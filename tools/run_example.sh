#!/bin/sh

set -eu

SCRIPT_DIR=$(CDPATH='' cd -- "$(dirname -- "$0")" && pwd -P)
REPO_ROOT=$(CDPATH='' cd -- "$SCRIPT_DIR/.." && pwd -P)
OUT_DIR=$REPO_ROOT/out/examples

. "$SCRIPT_DIR/common.sh"
ODIN_ARG=
SPEED=no
ALIKIT_ROOT_ARG=
while [ "$#" -gt 0 ]; do
	case "$1" in
		--odin)
			if [ "$#" -lt 2 ]; then echo "Usage: $0 [--odin PATH] [--speed] EXAMPLE [APP_ARGUMENT ...]" >&2; exit 2; fi
			ODIN_ARG=$2
			shift 2
			;;
		--speed) SPEED=yes; shift ;;
		--alikit-root)
			if [ "$#" -lt 2 ]; then echo "Usage: $0 [--odin PATH] [--speed] [--alikit-root PATH] EXAMPLE [APP_ARGUMENT ...]" >&2; exit 2; fi
			ALIKIT_ROOT_ARG=$2
			shift 2
			;;
		*) break ;;
	esac
done
if [ "$#" -lt 1 ]; then
	echo "Usage: $0 [--odin PATH] [--speed] EXAMPLE [APP_ARGUMENT ...]" >&2
	exit 2
fi

EXAMPLE=$1
shift
case "$EXAMPLE" in
		01_hello|02_form|03_async_list|04_custom_surface|05_inspector|06_secondary_windows|07_simple_appearance|08_control_gallery|09_retained_motion|11_third_party_component|12_custom_segmented_control|13_surface_gradients|14_shape_primitives|18_composable_select_parts|19_browser_alikit_showcase|19_timeline_lab|20_responsive_overlays|21_portable_lifetime|22_state_and_reuse|23_equalizer) ;;
	*) echo "Unknown numbered example: $EXAMPLE" >&2; exit 2 ;;
esac

ODIN=$(alicorn_resolve_odin "$ODIN_ARG")
ACCESSKIT_LINK_FLAGS=$(alicorn_accesskit_linker_flags)
EXECUTABLE=$OUT_DIR/$EXAMPLE
# --capture draws the example to a file instead of opening a window.
CAPTURE=no
for argument in "$@"; do if [ "$argument" = --capture ]; then CAPTURE=yes; fi; done

cd "$REPO_ROOT"
mkdir -p "$OUT_DIR"
build_example() {
	if [ "$SPEED" = yes ]; then set -- "$@" -o:speed; fi
	case "$EXAMPLE" in
		19_browser_alikit_showcase|19_timeline_lab) set -- "$@" -define:WGPU_SHARED=true ;;
	esac
	case "$EXAMPLE" in
		08_control_gallery|19_browser_alikit_showcase)
			ALIKIT_ROOT=$(alicorn_resolve_alikit_root "$ALIKIT_ROOT_ARG" "$REPO_ROOT")
			set -- "$@" "-collection:alikit=$ALIKIT_ROOT"
			;;
	esac
	if [ "$CAPTURE" = yes ]; then set -- "$@" -define:ALICORN_CAPTURE=true; fi
	alicorn_odin_with_linker_flags "$ODIN" "$ACCESSKIT_LINK_FLAGS" \
		build "examples/$EXAMPLE" "-collection:alicorn=$REPO_ROOT" "-out:$EXECUTABLE" "$@"
}

build_example
exec "$EXECUTABLE" "$@"
