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
		01_hello|02_form|03_async_list|04_custom_surface|05_inspector|06_secondary_windows|07_simple_appearance|08_control_gallery|09_retained_motion|11_third_party_component|12_custom_segmented_control|13_surface_gradients|14_shape_primitives|18_composable_select_parts|19_browser_alikit_showcase) ;;
	*) echo "Unknown numbered example: $EXAMPLE" >&2; exit 2 ;;
esac

ODIN=$(alicorn_resolve_odin "$ODIN_ARG")
ACCESSKIT_LINK_FLAGS=$(alicorn_accesskit_linker_flags)
EXECUTABLE=$OUT_DIR/$EXAMPLE

cd "$REPO_ROOT"
mkdir -p "$OUT_DIR"
if [ "$SPEED" = yes ]; then
	if [ "$EXAMPLE" = '08_control_gallery' ] || [ "$EXAMPLE" = '19_browser_alikit_showcase' ]; then
		ALIKIT_ROOT=$(alicorn_resolve_alikit_root "$ALIKIT_ROOT_ARG" "$REPO_ROOT")
		if [ "$EXAMPLE" = '19_browser_alikit_showcase' ]; then
			alicorn_odin_with_linker_flags "$ODIN" "$ACCESSKIT_LINK_FLAGS" \
				build "examples/$EXAMPLE" "-collection:alicorn=$REPO_ROOT" "-collection:alikit=$ALIKIT_ROOT" \
				-define:WGPU_SHARED=true -o:speed "-out:$EXECUTABLE"
		else
			alicorn_odin_with_linker_flags "$ODIN" "$ACCESSKIT_LINK_FLAGS" \
				build "examples/$EXAMPLE" "-collection:alicorn=$REPO_ROOT" "-collection:alikit=$ALIKIT_ROOT" -o:speed "-out:$EXECUTABLE"
		fi
	else
		alicorn_odin_with_linker_flags "$ODIN" "$ACCESSKIT_LINK_FLAGS" \
			build "examples/$EXAMPLE" "-collection:alicorn=$REPO_ROOT" -o:speed "-out:$EXECUTABLE"
	fi
else
	if [ "$EXAMPLE" = '08_control_gallery' ] || [ "$EXAMPLE" = '19_browser_alikit_showcase' ]; then
		ALIKIT_ROOT=$(alicorn_resolve_alikit_root "$ALIKIT_ROOT_ARG" "$REPO_ROOT")
		if [ "$EXAMPLE" = '19_browser_alikit_showcase' ]; then
			alicorn_odin_with_linker_flags "$ODIN" "$ACCESSKIT_LINK_FLAGS" \
				build "examples/$EXAMPLE" "-collection:alicorn=$REPO_ROOT" "-collection:alikit=$ALIKIT_ROOT" \
				-define:WGPU_SHARED=true "-out:$EXECUTABLE"
		else
			alicorn_odin_with_linker_flags "$ODIN" "$ACCESSKIT_LINK_FLAGS" \
				build "examples/$EXAMPLE" "-collection:alicorn=$REPO_ROOT" "-collection:alikit=$ALIKIT_ROOT" "-out:$EXECUTABLE"
		fi
	else
		alicorn_odin_with_linker_flags "$ODIN" "$ACCESSKIT_LINK_FLAGS" \
			build "examples/$EXAMPLE" "-collection:alicorn=$REPO_ROOT" "-out:$EXECUTABLE"
	fi
fi
if [ "$EXAMPLE" = '19_browser_alikit_showcase' ] && [ "$(uname -s)" = Linux ]; then
	WGPU_LIB_DIRECTORY=$(dirname -- "$ODIN")/vendor/wgpu/lib/wgpu-linux-x86_64-release/lib
	LD_LIBRARY_PATH=$WGPU_LIB_DIRECTORY${LD_LIBRARY_PATH:+:$LD_LIBRARY_PATH}
	export LD_LIBRARY_PATH
fi
exec "$EXECUTABLE" "$@"
