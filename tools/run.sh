#!/usr/bin/env bash
set -eo pipefail
SCRIPT_DIR=$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")" && pwd -P)
. "$SCRIPT_DIR/app_tools.sh"
alicorn_app_parse_args "$@"
alicorn_app_resolve_target
alicorn_app_require_sdl
alicorn_app_prepare
alicorn_app_build "$ALICORN_APP_OUTPUT" "${ALICORN_APP_ODIN_ARGS[@]}"
cd -- "$ALICORN_APP_PACKAGE_ROOT"
exec "$ALICORN_APP_OUTPUT" "${ALICORN_APP_ARGS[@]}"
