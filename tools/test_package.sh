#!/usr/bin/env bash
set -eo pipefail
SCRIPT_DIR=$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")" && pwd -P)
. "$SCRIPT_DIR/app_tools.sh"
alicorn_app_parse_args "$@"
[ "${#ALICORN_APP_ARGS[@]}" -eq 0 ] || { echo 'test.sh does not accept application arguments.' >&2; exit 2; }
alicorn_app_resolve_target
alicorn_app_require_sdl
alicorn_app_test
