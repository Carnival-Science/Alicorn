#!/bin/sh
set -eu

cd -- "$(dirname -- "$0")"
KILN_ROOT=$(pwd -P)
ALICORN="$KILN_ROOT/vendor/alicorn"
REPO_ROOT="$ALICORN"
. "$ALICORN/tools/common.sh"
ODIN=$(alicorn_resolve_odin '')
mkdir -p build/dependencies
cp "$ALICORN/dependencies/odin-accesskit.json" build/dependencies/
# Keep the pinned dependency cache in the build folder.
REPO_ROOT="$KILN_ROOT/build"
flags=$(alicorn_accesskit_linker_flags)
binding=$(alicorn_accesskit_binding_root)
library=$(alicorn_accesskit_library_directory)
export ALICORN_ACCESSKIT_BINDING_ROOT="$binding"
export ALICORN_ACCESSKIT_LIBRARY_DIRECTORY="$library"
export ALICORN_DARWIN_STATIC_WGPU=1

case "${1:-build}" in
	build) set -- build . -out:build/app ;;
	test) set -- test . -out:build/tests ;;
	check) flags=; set -- check . ;;
	*) echo "Usage: $0 [build|test|check]" >&2; exit 2 ;;
esac
alicorn_odin_with_linker_flags "$ODIN" "$flags" "$@" "-collection:alicorn=$ALICORN"
