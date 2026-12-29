#!/usr/bin/env bash
set -eo pipefail
SCRIPT_DIR=$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")" && pwd -P)
. "$SCRIPT_DIR/app_tools.sh"
PRINT_CONFIG=0
ARGUMENTS=()
for argument in "$@"; do
	if [ "$argument" = --print-config ]; then PRINT_CONFIG=1; else ARGUMENTS+=("$argument"); fi
done
if [ "$PRINT_CONFIG" -eq 1 ]; then
	# Standard output carries only the JSON; everything else is a diagnostic.
	exec 3>&1 1>&2
	# TARGET is optional here: the answer is the same for every package except
	# Alicorn's own Control Gallery.
	case "${ARGUMENTS[0]-}" in ''|-*) ARGUMENTS=("$ALICORN_APP_ROOT" "${ARGUMENTS[@]}") ;; esac
	alicorn_app_parse_args "${ARGUMENTS[@]}"
	alicorn_app_resolve_target
	alicorn_app_require_sdl
	alicorn_app_prepare
	# Print nothing at all unless the whole document could be produced.
	CONFIG=$(alicorn_app_print_config)
	printf '%s\n' "$CONFIG" >&3
	exit 0
fi
alicorn_app_parse_args "$@"
[ "${#ALICORN_APP_ARGS[@]}" -eq 0 ] || { echo 'build.sh does not accept application arguments; use run.sh.' >&2; exit 2; }
alicorn_app_resolve_target
alicorn_app_require_sdl
alicorn_app_prepare
alicorn_app_build "$ALICORN_APP_OUTPUT" "${ALICORN_APP_ODIN_ARGS[@]}"
alicorn_app_stage_sdl "$(dirname -- "$ALICORN_APP_OUTPUT")"
printf 'Built %s\n' "$ALICORN_APP_OUTPUT"
