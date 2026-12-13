#!/usr/bin/env bash
set -eo pipefail
cd -- "$(dirname -- "${BASH_SOURCE[0]}")"
project=$PWD
. "$project/vendor/alicorn/tools/app_tools.sh"
# The upstream helper uses REPO_ROOT for its dependency cache and pin.
# Keep the supplied toolkit immutable by redirecting both to the build folder.
REPO_ROOT=$project/build/native-deps
mkdir -p "$REPO_ROOT/dependencies"
cp "$ALICORN_APP_ROOT/dependencies/odin-accesskit.json" "$REPO_ROOT/dependencies/"
alicorn_app_parse_args . --output "$project/build/app"
alicorn_app_resolve_target
alicorn_app_require_sdl
alicorn_app_prepare
case "${1:-build}" in
	build)
		alicorn_app_build "$ALICORN_APP_OUTPUT" "${ALICORN_APP_ODIN_ARGS[@]}"
		alicorn_app_stage_sdl "$(dirname -- "$ALICORN_APP_OUTPUT")"
		;;
	test)
		alicorn_odin_with_linker_flags "$ALICORN_APP_ODIN" "$ALICORN_APP_LINK_FLAGS" \
			test . "${ALICORN_APP_COLLECTION_ARGS[@]}" "-out:$ALICORN_APP_TEST_OUTPUT"
		;;
	*) echo 'Usage: ./build_native.sh [build|test]' >&2; exit 2 ;;
esac
