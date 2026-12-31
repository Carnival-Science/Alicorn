#!/bin/sh

set -eu

SCRIPT_DIR=$(CDPATH='' cd -- "$(dirname -- "$0")" && pwd -P)
KIT_ROOT=$(CDPATH='' cd -- "$SCRIPT_DIR/.." && pwd -P)
REPO_ROOT=$(CDPATH='' cd -- "$KIT_ROOT/.." && pwd -P)
. "$REPO_ROOT/tools/common.sh"

python3 "$KIT_ROOT/tools/validate_registry.py" --root "$REPO_ROOT"

ODIN_ARG=
while [ "$#" -gt 0 ]; do
	case "$1" in
		--odin)
			[ "$#" -ge 2 ] || { echo "Usage: $0 [--odin PATH]" >&2; exit 2; }
			ODIN_ARG=$2
			shift 2
			;;
		*) echo "Usage: $0 [--odin PATH]" >&2; exit 2 ;;
	esac
done

ODIN=$(alicorn_resolve_odin "$ODIN_ARG")
ACCESSKIT_LINK_FLAGS=$(alicorn_accesskit_linker_flags)
OUT_DIR=$REPO_ROOT/out/kit
mkdir -p "$OUT_DIR"
cd "$REPO_ROOT"

packages='
palette_model
tree_model
theme_contract
selection
radio_group
progress
segmented
examples/selection_styles
notices
sidebar
table
examples/table
data_grid
examples/data_grid
scroll_area
menu
dialog
command_palette
tree_view
palette_parts
icon_picker
number_field
xy_pad
'

for package in $packages; do
	name=$(printf '%s' "$package" | tr '/' '_')
	echo "Testing Kit package $package"
	alicorn_odin_with_linker_flags "$ODIN" "$ACCESSKIT_LINK_FLAGS" \
		test "kit/$package" -define:ODIN_TEST_THREADS=1 -define:WGPU_SHARED=true \
		"-collection:alicorn=$REPO_ROOT" "-out:$OUT_DIR/${name}_tests"
done

for example in kit/examples/*; do
	[ -f "$example/main.odin" ] || continue
	name=${example##*/}
	echo "Building Kit example $name"
	alicorn_odin_with_linker_flags "$ODIN" "$ACCESSKIT_LINK_FLAGS" \
		build "$example" "-collection:alicorn=$REPO_ROOT" "-define:WGPU_SHARED=true" "-out:$OUT_DIR/${name}_example"
done
