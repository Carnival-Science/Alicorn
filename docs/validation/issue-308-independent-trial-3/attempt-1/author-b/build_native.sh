#!/usr/bin/env bash
set -euo pipefail
cd -- "$(dirname -- "${BASH_SOURCE[0]}")"
alicorn_root="$PWD/vendor/alicorn"
source "$alicorn_root/tools/common.sh"

# Keep the helper's dependency cache next to the binaries.
REPO_ROOT="$PWD/build/support"
mkdir -p "$REPO_ROOT/dependencies"
cp "$alicorn_root/dependencies/odin-accesskit.json" "$REPO_ROOT/dependencies/"
odin_exe=$(alicorn_resolve_odin "")
link_flags=$(alicorn_accesskit_linker_flags)
case "${1:-build}" in
    build) output=build/app ;;
    test) output=build/app-tests ;;
    *) printf 'Usage: %s [build|test]\n' "$0" >&2; exit 2 ;;
esac
mode=${1:-build}
shift "$(($# > 0 ? 1 : 0))"
alicorn_odin_with_linker_flags "$odin_exe" "$link_flags" "$mode" . \
    "-collection:alicorn=$alicorn_root" "-out:$output" "$@"
