#!/bin/sh

set -eu

SCRIPT_DIR=$(CDPATH='' cd -- "$(dirname -- "$0")" && pwd -P)
REPO_ROOT=$(CDPATH='' cd -- "$SCRIPT_DIR/.." && pwd -P)
OUT_DIR=$REPO_ROOT/out

case "${1-}" in
	''|--odin|--alikit-root) ;;
	*) exec bash "$SCRIPT_DIR/check_package.sh" "$@" ;;
esac

if [ ! -f "$REPO_ROOT/tests/main.odin" ]; then
	echo 'The full repository checks require the full Alicorn checkout. Pass a package target to check it.' >&2
	exit 2
fi

. "$SCRIPT_DIR/common.sh"
ODIN_ARG=
ALIKIT_ROOT_ARG=
while [ "$#" -gt 0 ]; do
	case "$1" in
		--odin)
			if [ "$#" -lt 2 ]; then echo "Usage: $0 [--odin PATH] [--alikit-root PATH]" >&2; exit 2; fi
			ODIN_ARG=$2
			shift 2
			;;
		--alikit-root)
			if [ "$#" -lt 2 ]; then echo "Usage: $0 [--odin PATH] [--alikit-root PATH]" >&2; exit 2; fi
			ALIKIT_ROOT_ARG=$2
			shift 2
			;;
		*) echo "Usage: $0 [--odin PATH] [--alikit-root PATH]" >&2; exit 2 ;;
	esac
done
ODIN=$(alicorn_resolve_odin "$ODIN_ARG")
ACCESSKIT_LINK_FLAGS=$(alicorn_accesskit_linker_flags)
ALIKIT_ROOT=$(alicorn_resolve_alikit_root "$ALIKIT_ROOT_ARG" "$REPO_ROOT")

cd "$REPO_ROOT"
mkdir -p "$OUT_DIR"

ACCESSKIT_BINDING_ROOT=$(alicorn_accesskit_binding_root)
sh "$ACCESSKIT_BINDING_ROOT/tools/check.sh" --odin "$ODIN" --cache-root "$(alicorn_accesskit_cache_root)"

sh "$SCRIPT_DIR/check_web_ui_package.sh" --odin "$ODIN"

git diff --check

"$ODIN" build tests "-out:$OUT_DIR/alicorn_tests"
"$ODIN" build benchmarks "-out:$OUT_DIR/alicorn_benchmarks"
"$SCRIPT_DIR/build_examples.sh" --odin "$ODIN" --alikit-root "$ALIKIT_ROOT"
alicorn_odin_with_linker_flags "$ODIN" "$ACCESSKIT_LINK_FLAGS" \
	test examples/01_hello "-collection:alicorn=$REPO_ROOT" "-out:$OUT_DIR/alicorn_hello_tests"
mkdir -p "$OUT_DIR/fixtures"
for fixture in tests/fixtures/* tools/runa_text; do
	[ -f "$fixture/main.odin" ] || continue
	# The issue #121 plugin host is a Win32 HWND fixture; its acceptance runner
	# is tools/validate_plugin_host.ps1. Building it on macOS/Linux cannot work
	# (win package), while the adapter itself still compile-checks its typed
	# refusal path.
	case "$fixture" in
		tests/fixtures/plugin_host) continue ;;
	esac
	name=${fixture##*/}
	alicorn_odin_with_linker_flags "$ODIN" "$ACCESSKIT_LINK_FLAGS" \
		build "$fixture" "-collection:alicorn=$REPO_ROOT" "-out:$OUT_DIR/fixtures/$name.bin"
done

"$OUT_DIR/alicorn_tests"
"$ODIN" test runtime
alicorn_odin_with_linker_flags "$ODIN" "$ACCESSKIT_LINK_FLAGS" \
	test ui "-collection:alicorn=$REPO_ROOT" "-out:$OUT_DIR/alicorn_ui_tests"
alicorn_odin_with_linker_flags "$ODIN" "$ACCESSKIT_LINK_FLAGS" \
	test testui "-collection:alicorn=$REPO_ROOT" "-out:$OUT_DIR/alicorn_testui_tests"
"$ODIN" test theme
"$ODIN" build tools/theme "-out:$OUT_DIR/alicorn_theme"
"$OUT_DIR/alicorn_theme" check theme/testdata/minimal.json
"$OUT_DIR/alicorn_theme" check theme/testdata/extends_base.json
mkdir -p "$OUT_DIR/theme_codegen_smoke"
"$OUT_DIR/alicorn_theme" compile theme/testdata/minimal.json \
    --output "$OUT_DIR/theme_codegen_smoke/generated.odin" \
    --symbol TEST_THEME --runtime-import ../../runtime
"$ODIN" check "$OUT_DIR/theme_codegen_smoke" -no-entry-point
"$OUT_DIR/alicorn_theme" explain theme/testdata/minimal.json color.primary
if "$OUT_DIR/alicorn_theme" check theme/testdata/invalid.json; then
    echo 'theme CLI accepted an unsupported length unit' >&2
    exit 1
fi
