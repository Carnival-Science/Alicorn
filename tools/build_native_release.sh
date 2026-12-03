#!/bin/bash
# Packaging path for macOS. This script deliberately selects the static
# wgpu-native contract (ALICORN_DARWIN_STATIC_WGPU=1): bundled apps must not
# depend on the developer-machine rpath that the shared build/test selection
# adds. Native fixtures keep building against the shared dylib; see
# .github/workflows/webgpu-macos.yml, which exercises both halves together.
set -e

usage() {
	cat >&2 <<'EOF'
Usage: build_native_release.sh [--odin PATH] [--metadata package.json] \
  [--app DIRECTORY] [--sdl-linkage static|shared] [--output DIRECTORY] \
  [--smoke-test|--skip-smoke-test] [-- ODIN-ARG ...]
EOF
}

SCRIPT_DIR=$(CDPATH='' cd -- "$(dirname -- "$0")" && pwd -P)
REPO_ROOT=$(CDPATH='' cd -- "$SCRIPT_DIR/.." && pwd -P)
CALLER_DIR=$PWD
ODIN_ARG=
APP_ARG=
METADATA=
SDL_LINKAGE=static
OUTPUT=
SMOKE=1
ODIN_ARGS=()
while [ "$#" -gt 0 ]; do
	case "$1" in
		--odin) [ "$#" -ge 2 ] || { usage; exit 2; }; ODIN_ARG=$2; shift 2 ;;
		--app) [ "$#" -ge 2 ] || { usage; exit 2; }; APP_ARG=$2; shift 2 ;;
		--metadata) [ "$#" -ge 2 ] || { usage; exit 2; }; METADATA=$2; shift 2 ;;
		--sdl-linkage) [ "$#" -ge 2 ] || { usage; exit 2; }; SDL_LINKAGE=$2; shift 2 ;;
		--output) [ "$#" -ge 2 ] || { usage; exit 2; }; OUTPUT=$2; shift 2 ;;
		--smoke-test) SMOKE=1; shift ;;
		--skip-smoke-test) SMOKE=0; shift ;;
		--) shift; ODIN_ARGS=("$@"); break ;;
		*) usage; exit 2 ;;
	esac
done
case "$SDL_LINKAGE" in static|shared) ;; *) usage; exit 2 ;; esac

. "$SCRIPT_DIR/common.sh"
. "$SCRIPT_DIR/macos_sdl.sh"
ODIN=$(alicorn_resolve_odin "$ODIN_ARG")
if [ -z "$METADATA" ]; then
	if [ -n "$APP_ARG" ]; then METADATA=$APP_ARG/package.json; else METADATA=$REPO_ROOT/examples/01_hello/package.json; fi
fi
case "$METADATA" in /*) METADATA_PATH=$METADATA ;; *) METADATA_PATH=$CALLER_DIR/$METADATA ;; esac
[ -f "$METADATA_PATH" ] || { echo "Metadata file not found: $METADATA_PATH" >&2; exit 2; }
METADATA_PATH=$(CDPATH='' cd -- "$(dirname -- "$METADATA_PATH")" && pwd -P)/$(basename -- "$METADATA_PATH")
[ -f "$METADATA_PATH" ] || { echo "Metadata file not found: $METADATA_PATH" >&2; exit 2; }
APP_NAME=$(python3 -c 'import json,sys; print(json.load(open(sys.argv[1], encoding="utf-8"))["executableName"])' "$METADATA_PATH")
if [ -n "$APP_ARG" ]; then
	case "$APP_ARG" in /*) APP_PATH=$APP_ARG ;; *) APP_PATH=$CALLER_DIR/$APP_ARG ;; esac
	APP_PACKAGE=$(CDPATH='' cd -- "$APP_PATH" && pwd -P) || { echo "Application directory not found: $APP_ARG" >&2; exit 2; }
	[ -f "$APP_PACKAGE/main.odin" ] || { echo "Application must contain main.odin: $APP_PACKAGE" >&2; exit 2; }
else
	APP_PACKAGE=$(python3 -c 'import json,sys; print(json.load(open(sys.argv[1], encoding="utf-8"))["odinPackage"])' "$METADATA_PATH")
	case "$APP_PACKAGE" in /*) ;; *) APP_PACKAGE=$REPO_ROOT/$APP_PACKAGE ;; esac
fi
if [ -z "$OUTPUT" ]; then
	if [ -n "$APP_ARG" ]; then OUTPUT=$APP_PACKAGE/dist/$APP_NAME; else OUTPUT=$REPO_ROOT/out/native-package/macos; fi
fi
OUT_ROOT="$REPO_ROOT/out/native-package"
SDL_ROOT="$OUT_ROOT/sdl-3.4.20"
# Packages must not embed developer-machine rpaths and keep the static link
# contract. The shared wgpu-native selection is for build/test consumers that
# also link AccessKit.
#
# Evidence boundary: the default metadata packages 01_hello, an SDL_GPU
# consumer that does not import wgpu at all. A green run here proves the
# EXISTING packaging contract has not regressed (static SDL3, no leaked rpath).
# It is NOT evidence that a production WebGPU application packages with static
# wgpu-native plus AccessKit. Desktop acceptance still requires packaging and
# launching an actual WebGPU consumer; see docs/webgpu-migration.md Phase 4.
ALICORN_DARWIN_STATIC_WGPU=1
export ALICORN_DARWIN_STATIC_WGPU
RELEASE_ARGS=(-o:speed)
for argument in "${ODIN_ARGS[@]}"; do
	case "$argument" in -o:*) RELEASE_ARGS=(); break ;; esac
done
alicorn_build_pinned_macos_sdl "$SDL_LINKAGE" "$SDL_ROOT"
SOURCE=$ALICORN_MACOS_SDL_SOURCE_DIR
PREFIX=$ALICORN_MACOS_SDL_PREFIX
SDL_RUNTIME=$ALICORN_MACOS_SDL_RUNTIME
SDL_LICENSE=$ALICORN_MACOS_SDL_LICENSE
SDL_VERSION=$ALICORN_MACOS_SDL_VERSION
ACCESSKIT_LINK_FLAGS=$(alicorn_accesskit_linker_flags)
ACCESSKIT_ROOT="$REPO_ROOT/.deps/accesskit/accesskit-c-0.23.1"
ACCESSKIT_BINDING_ROOT=$(alicorn_accesskit_binding_root)

for tool in python3; do
	command -v "$tool" >/dev/null 2>&1 || { echo "Required packaging tool not found: $tool" >&2; exit 127; }
done

SDL_LINK_FLAGS=
if [ "$SDL_LINKAGE" = static ]; then
	command -v pkg-config >/dev/null 2>&1 || { echo 'Static SDL link flags require pkg-config (install pkgconf).'; exit 127; }
	SDL_LINK_FLAGS="-L$PREFIX/lib"
	SDL_LINK_FLAGS="$SDL_LINK_FLAGS $(PKG_CONFIG_PATH="$PREFIX/lib/pkgconfig" pkg-config --static --libs-only-other sdl3)"
	# Odin's system:SDL3 import can retain a dylib load command even when the
	# pinned archive is on the search path. Force that archive into the
	# executable, then remove the now-unneeded dylib load command.
	SDL_LINK_FLAGS="$SDL_LINK_FLAGS -Wl,-force_load,$PREFIX/lib/libSDL3.a -Wl,-dead_strip_dylibs"
else
	SDL_LINK_FLAGS="-L$PREFIX/lib"
fi

BUILT="$OUT_ROOT/$APP_NAME"
cd "$REPO_ROOT"
if [ -n "$SDL_LINK_FLAGS" ]; then
	LINK_FLAGS="$ACCESSKIT_LINK_FLAGS $SDL_LINK_FLAGS"
else
	LINK_FLAGS="$ACCESSKIT_LINK_FLAGS"
fi
# The packaging link flags are explicit; do not let a CI-wide development
# rpath (ALICORN_SDL_LINK_FLAGS) leak into the bundled executable.
ALICORN_SKIP_SDL_LINK_FLAGS=1 alicorn_odin_with_linker_flags "$ODIN" "$LINK_FLAGS" \
	build "$APP_PACKAGE" "-collection:alicorn=$REPO_ROOT" "-out:$BUILT" "${RELEASE_ARGS[@]}" "${ODIN_ARGS[@]}"

# Fail fast if the shared build/test selection leaks its developer-machine
# rpath into a package. tools/package_macos.py audits the finished bundle too;
# checking here names the packaging contract before bundling begins.
if command -v otool >/dev/null 2>&1; then
	unexpected_rpaths=$(otool -l "$BUILT" | awk '
		$1 == "cmd" && $2 == "LC_RPATH" { expecting = 1; next }
		expecting && $1 == "path" { print $2; expecting = 0 }
	' | grep -Ev '^(@executable_path|@loader_path|/usr/lib|/System/Library)(/|$)' || true)
	if [ -n "$unexpected_rpaths" ]; then
		echo 'Packaged executable embeds an unexpected LC_RPATH:' >&2
		printf '%s\n' "$unexpected_rpaths" >&2
		echo 'Packaging must keep ALICORN_DARWIN_STATIC_WGPU=1 and avoid developer-machine rpaths.' >&2
		exit 1
	fi
fi

PACKAGE_ARGS=(
	"$SCRIPT_DIR/package_macos.py"
	--executable "$BUILT"
	--metadata "$METADATA_PATH"
	--linkage "$SDL_LINKAGE"
	--sdl-version "$SDL_VERSION"
	--sdl-license "$SDL_LICENSE"
	--accesskit-license-apache "$ACCESSKIT_ROOT/LICENSE-APACHE"
	--accesskit-license-mit "$ACCESSKIT_ROOT/LICENSE-MIT"
	--accesskit-license-chromium "$ACCESSKIT_ROOT/LICENSE.chromium"
	--accesskit-authors "$ACCESSKIT_ROOT/AUTHORS"
	--accesskit-binding-license "$ACCESSKIT_BINDING_ROOT/LICENSE"
)
case "$OUTPUT" in
	/*) PACKAGE_ARGS+=(--output "$OUTPUT") ;;
	*) PACKAGE_ARGS+=(--output "$CALLER_DIR/$OUTPUT") ;;
esac
if [ -n "$SDL_RUNTIME" ]; then PACKAGE_ARGS+=(--sdl-runtime "$SDL_RUNTIME"); fi
if [ -n "$SDL_RUNTIME" ]; then PACKAGE_ARGS+=(--sdl-runtime-provider pinned-source); fi
if [ "$SMOKE" -eq 1 ]; then PACKAGE_ARGS+=(--smoke-test); fi
python3 "${PACKAGE_ARGS[@]}"
