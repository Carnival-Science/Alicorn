#!/bin/sh
# Builds tests/fixtures/titlebar_drag for tools/validate_titlebar_drag.py.
# Usage: build_titlebar_drag.sh [OUTPUT]
set -eu
SCRIPT_DIR=$(CDPATH='' cd -- "$(dirname -- "$0")" && pwd -P)
REPO_ROOT=$(CDPATH='' cd -- "$SCRIPT_DIR/.." && pwd -P)
. "$SCRIPT_DIR/common.sh"
ODIN=$(alicorn_resolve_odin "")
cd "$REPO_ROOT"
mkdir -p out
OUTPUT=${1:-out/titlebar_drag}
# Static wgpu-native and static AccessKit both carry Rust's runtime.
alicorn_odin_with_linker_flags "$ODIN" "$(alicorn_accesskit_linker_flags)" \
	build tests/fixtures/titlebar_drag "-collection:alicorn=$REPO_ROOT" -define:WGPU_SHARED=true "-out:$OUTPUT"
