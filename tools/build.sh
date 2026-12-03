#!/usr/bin/env bash
set -eo pipefail
SCRIPT_DIR=$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")" && pwd -P)
. "$SCRIPT_DIR/app_tools.sh"
alicorn_app_parse_args "$@"
[ "${#ALICORN_APP_ARGS[@]}" -eq 0 ] || { echo 'build.sh does not accept application arguments; use run.sh.' >&2; exit 2; }
alicorn_app_resolve_target
alicorn_app_require_sdl
alicorn_app_prepare
alicorn_app_build "$ALICORN_APP_OUTPUT" "${ALICORN_APP_ODIN_ARGS[@]}"
alicorn_app_stage_sdl "$(dirname -- "$ALICORN_APP_OUTPUT")"
printf 'Built %s\n' "$ALICORN_APP_OUTPUT"
