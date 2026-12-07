#!/bin/sh
set -eu

usage() {
	cat >&2 <<'EOF'
Usage: tools/build_consumer.sh --app DIRECTORY [--odin PATH] [--output FILE] [--webgpu]

Build an external Odin application against this Alicorn source distribution.
The output defaults to APP/build/<app-name>.
EOF
}

APP=
OUTPUT=
ODIN_ARG=
WEBGPU=0
while [ "$#" -gt 0 ]; do
	case "$1" in
		--app)
			[ "$#" -ge 2 ] || { usage; exit 2; }
			APP=$2
			shift 2
			;;
		--output)
			[ "$#" -ge 2 ] || { usage; exit 2; }
			OUTPUT=$2
			shift 2
			;;
		--odin)
			[ "$#" -ge 2 ] || { usage; exit 2; }
			ODIN_ARG=$2
			shift 2
			;;
		--webgpu)
			WEBGPU=1
			shift
			;;
		-h|--help)
			usage
			exit 0
			;;
		*)
			echo "Unknown argument: $1" >&2
			usage
			exit 2
			;;
	esac
done

[ -n "$APP" ] || { usage; exit 2; }
case "$APP" in
	/*) ;;
	*) APP=$PWD/$APP ;;
esac
[ -d "$APP" ] || { echo "Application directory not found: $APP" >&2; exit 1; }
[ -f "$APP/main.odin" ] || { echo "Application must contain main.odin: $APP" >&2; exit 1; }
APP=$(CDPATH='' cd -- "$APP" && pwd -P)
[ -f "$APP/main.odin" ] || { echo "Application must contain main.odin: $APP" >&2; exit 1; }
SCRIPT_DIR=$(CDPATH='' cd -- "$(dirname -- "$0")" && pwd -P)
set -- "$APP"
[ -z "$ODIN_ARG" ] || set -- "$@" --odin "$ODIN_ARG"
[ -z "$OUTPUT" ] || set -- "$@" --output "$OUTPUT"
[ "$WEBGPU" -eq 0 ] || set -- "$@" --webgpu
exec bash "$SCRIPT_DIR/build.sh" "$@"
