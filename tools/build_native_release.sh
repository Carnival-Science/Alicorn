#!/bin/bash
# Packaging path for macOS. SDL_GPU apps keep the static wgpu-native contract.
# WebGPU packages default to Odin's shared runtime; static wgpu-native requires
# a build-only shared-AccessKit binding overlay to avoid duplicate Rust symbols.
set -eu

usage() {
	cat >&2 <<'EOF'
Usage: build_native_release.sh [--odin PATH] [--metadata package.json] \
  [--sdl-linkage static|shared] [--output DIRECTORY] [--webgpu] \
  [--wgpu-linkage static|shared] [--accesskit-linkage static|shared] \
  [--skip-smoke-test]
EOF
}

SCRIPT_DIR=$(CDPATH='' cd -- "$(dirname -- "$0")" && pwd -P)
REPO_ROOT=$(CDPATH='' cd -- "$SCRIPT_DIR/.." && pwd -P)
ODIN_ARG=
METADATA=examples/01_hello/package.json
SDL_LINKAGE=static
OUTPUT=out/native-package/macos
SMOKE=1
WEBGPU=0
WGPU_LINKAGE=shared
ACCESSKIT_LINKAGE=static
while [ "$#" -gt 0 ]; do
	case "$1" in
		--odin) ODIN_ARG=$2; shift 2 ;;
		--metadata) METADATA=$2; shift 2 ;;
		--sdl-linkage) SDL_LINKAGE=$2; shift 2 ;;
		--output) OUTPUT=$2; shift 2 ;;
		--webgpu) WEBGPU=1; shift ;;
		--wgpu-linkage) WGPU_LINKAGE=$2; shift 2 ;;
		--accesskit-linkage) ACCESSKIT_LINKAGE=$2; shift 2 ;;
		--skip-smoke-test) SMOKE=0; shift ;;
		*) usage; exit 2 ;;
	esac
done
case "$SDL_LINKAGE" in static|shared) ;; *) usage; exit 2 ;; esac
case "$WGPU_LINKAGE" in static|shared) ;; *) usage; exit 2 ;; esac
case "$ACCESSKIT_LINKAGE" in static|shared) ;; *) usage; exit 2 ;; esac
if [ "$WEBGPU" -eq 0 ] && [ "$ACCESSKIT_LINKAGE" != static ]; then
	echo '--accesskit-linkage shared is available only for WebGPU packages.' >&2
	exit 2
fi
if [ "$WEBGPU" -eq 1 ] && [ "$WGPU_LINKAGE" = static ] && [ "$ACCESSKIT_LINKAGE" != shared ]; then
	echo 'Static wgpu-native requires --accesskit-linkage shared because both static Rust runtimes define rust_eh_personality.' >&2
	exit 2
fi

. "$SCRIPT_DIR/common.sh"
. "$SCRIPT_DIR/macos_sdl.sh"
ODIN=$(alicorn_resolve_odin "$ODIN_ARG")
METADATA_PATH="$REPO_ROOT/$METADATA"
[ -f "$METADATA_PATH" ] || { echo "Metadata file not found: $METADATA_PATH" >&2; exit 2; }
APP_PACKAGE=$(python3 -c 'import json,sys; print(json.load(open(sys.argv[1], encoding="utf-8"))["odinPackage"])' "$METADATA_PATH")
APP_NAME=$(python3 -c 'import json,sys; print(json.load(open(sys.argv[1], encoding="utf-8"))["executableName"])' "$METADATA_PATH")
OUT_ROOT="$REPO_ROOT/out/native-package"
SDL_ROOT="$OUT_ROOT/sdl-3.4.20"
WGPU_RUNTIME=
WGPU_STATIC_LIBRARY=
WGPU_LIB_DIRECTORY=
ALICORN_ACCESSKIT_BINDING_ROOT=
ALICORN_ACCESSKIT_LIBRARY_DIRECTORY=
ACCESSKIT_RUNTIME=
ACCESSKIT_SOURCE_ROOT=$(alicorn_accesskit_binding_root)
ACCESSKIT_BINDING_ROOT=$ACCESSKIT_SOURCE_ROOT
if [ "$WEBGPU" -eq 1 ]; then
	case "$(uname -m)" in
		arm64|aarch64) WGPU_ARCH=aarch64; ACCESSKIT_ARCH=arm64 ;;
		x86_64) WGPU_ARCH=x86_64; ACCESSKIT_ARCH=x86_64 ;;
		*) echo "Unsupported macOS WebGPU architecture: $(uname -m)" >&2; exit 1 ;;
	esac
	WGPU_LIB_DIRECTORY="$(dirname -- "$ODIN")/vendor/wgpu/lib/wgpu-macos-$WGPU_ARCH-release/lib"
	if [ "$WGPU_LINKAGE" = shared ]; then
		WGPU_RUNTIME="$WGPU_LIB_DIRECTORY/libwgpu_native.dylib"
		if [ ! -s "$WGPU_RUNTIME" ]; then
			echo "Pinned shared wgpu-native library not found: $WGPU_RUNTIME" >&2
			exit 1
		fi
		unset ALICORN_DARWIN_STATIC_WGPU
	else
		WGPU_STATIC_LIBRARY="$WGPU_LIB_DIRECTORY/libwgpu_native.a"
		if [ ! -s "$WGPU_STATIC_LIBRARY" ]; then
			echo "Pinned static wgpu-native library not found: $WGPU_STATIC_LIBRARY" >&2
			exit 1
		fi
		ALICORN_DARWIN_STATIC_WGPU=1
		export ALICORN_DARWIN_STATIC_WGPU
	fi
	if [ "$ACCESSKIT_LINKAGE" = shared ]; then
		# Bootstrap verifies and extracts the pinned C release; use only its
		# architecture-matched shared image for this build.
		alicorn_accesskit_library_directory >/dev/null
		ACCESSKIT_RUNTIME="$REPO_ROOT/.deps/accesskit/accesskit-c-0.23.1/lib/macos/$ACCESSKIT_ARCH/shared/libaccesskit.dylib"
		if [ ! -s "$ACCESSKIT_RUNTIME" ]; then
			echo "Pinned shared AccessKit library not found: $ACCESSKIT_RUNTIME" >&2
			exit 1
		fi
		ACCESSKIT_LIBRARY_DIRECTORY=$(dirname -- "$ACCESSKIT_RUNTIME")
		ACCESSKIT_BINDING_OVERLAY="$OUT_ROOT/odin-accesskit-shared"
		python3 "$SCRIPT_DIR/patch_odin_accesskit_shared.py" \
			--source-root "$ACCESSKIT_SOURCE_ROOT" \
			--output-root "$ACCESSKIT_BINDING_OVERLAY"
		ACCESSKIT_BINDING_ROOT=$ACCESSKIT_BINDING_OVERLAY
		ALICORN_ACCESSKIT_BINDING_ROOT=$ACCESSKIT_BINDING_ROOT
		ALICORN_ACCESSKIT_LIBRARY_DIRECTORY=$ACCESSKIT_LIBRARY_DIRECTORY
	fi
else
	# SDL_GPU packages keep the static-wgpu contract and do not acquire a wgpu
	# runtime dependency merely because the SDK is installed.
	ALICORN_DARWIN_STATIC_WGPU=1
	export ALICORN_DARWIN_STATIC_WGPU
fi
alicorn_build_pinned_macos_sdl "$SDL_LINKAGE" "$SDL_ROOT"
SOURCE=$ALICORN_MACOS_SDL_SOURCE_DIR
PREFIX=$ALICORN_MACOS_SDL_PREFIX
SDL_RUNTIME=$ALICORN_MACOS_SDL_RUNTIME
SDL_LICENSE=$ALICORN_MACOS_SDL_LICENSE
SDL_VERSION=$ALICORN_MACOS_SDL_VERSION
ACCESSKIT_ROOT="$REPO_ROOT/.deps/accesskit/accesskit-c-0.23.1"
if [ "$ACCESSKIT_LINKAGE" = shared ]; then
	ACCESSKIT_LINK_FLAGS=
	# The dylib is loaded at process startup and is bundled into the app below.
	# Static AccessKit linker flags would reintroduce the duplicate Rust runtime.
else
	ACCESSKIT_LINK_FLAGS=$(alicorn_accesskit_linker_flags)
	ACCESSKIT_LIBRARY_DIRECTORY=$(alicorn_accesskit_library_directory)
fi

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
ALICORN_ACCESSKIT_BINDING_ROOT="$ACCESSKIT_BINDING_ROOT" \
ALICORN_ACCESSKIT_LIBRARY_DIRECTORY="${ACCESSKIT_LIBRARY_DIRECTORY:-}" \
ALICORN_SKIP_SDL_LINK_FLAGS=1 alicorn_odin_with_linker_flags "$ODIN" "$LINK_FLAGS" \
	build "$APP_PACKAGE" "-collection:alicorn=$REPO_ROOT" "-out:$BUILT" -o:speed

# A shared WebGPU development build gets an absolute Odin SDK rpath from the
# common linker helper. The bundle stages the exact dylib into Frameworks, so
# remove that development-only path before the package audit adds its relative
# @executable_path/../Frameworks rpath.
if [ "$WEBGPU" -eq 1 ] && [ "$WGPU_LINKAGE" = shared ]; then
	if ! otool -l "$BUILT" | grep -F "path $WGPU_LIB_DIRECTORY " >/dev/null; then
		echo "Expected WebGPU SDK rpath missing from packaged executable: $WGPU_LIB_DIRECTORY" >&2
		exit 1
	fi
	install_name_tool -delete_rpath "$WGPU_LIB_DIRECTORY" "$BUILT"
fi

# Fail fast if a developer-machine rpath remains. tools/package_macos.py audits
# the finished bundle too; checking here names the packaging contract before
# bundling begins.
if command -v otool >/dev/null 2>&1; then
	unexpected_rpaths=$(otool -l "$BUILT" | awk '
		$1 == "cmd" && $2 == "LC_RPATH" { expecting = 1; next }
		expecting && $1 == "path" { print $2; expecting = 0 }
	' | grep -Ev '^(@executable_path|@loader_path|/usr/lib|/System/Library)(/|$)' || true)
	if [ -n "$unexpected_rpaths" ]; then
		echo 'Packaged executable embeds an unexpected LC_RPATH:' >&2
		printf '%s\n' "$unexpected_rpaths" >&2
		echo 'Packaged executables must not retain developer-machine rpaths.' >&2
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
	--accesskit-binding-license "$ACCESSKIT_SOURCE_ROOT/LICENSE"
)
case "$OUTPUT" in
	/*) PACKAGE_ARGS+=(--output "$OUTPUT") ;;
	*) PACKAGE_ARGS+=(--output "$REPO_ROOT/$OUTPUT") ;;
esac
if [ -n "$SDL_RUNTIME" ]; then PACKAGE_ARGS+=(--sdl-runtime "$SDL_RUNTIME"); fi
if [ -n "$SDL_RUNTIME" ]; then PACKAGE_ARGS+=(--sdl-runtime-provider pinned-source); fi
if [ "$WEBGPU" -eq 1 ]; then
	PACKAGE_ARGS+=(--smoke-validation webgpu-first-present --smoke-argument=--smoke --smoke-argument=--timings)
	WGPU_LICENSE_ROOT="$REPO_ROOT/dependencies/licenses/wgpu-native-v29.0.1.1"
	PACKAGE_ARGS+=(--wgpu-license-apache "$WGPU_LICENSE_ROOT/LICENSE-APACHE.txt")
	PACKAGE_ARGS+=(--wgpu-license-mit "$WGPU_LICENSE_ROOT/LICENSE-MIT.txt")
	if [ "$WGPU_LINKAGE" = shared ]; then
		PACKAGE_ARGS+=(--wgpu-runtime "$WGPU_RUNTIME")
	else
		PACKAGE_ARGS+=(--wgpu-static-library "$WGPU_STATIC_LIBRARY")
	fi
	if [ "$ACCESSKIT_LINKAGE" = shared ]; then PACKAGE_ARGS+=(--private-library "$ACCESSKIT_RUNTIME"); fi
fi
if [ "$SMOKE" -eq 1 ]; then PACKAGE_ARGS+=(--smoke-test); fi
python3 "${PACKAGE_ARGS[@]}"
