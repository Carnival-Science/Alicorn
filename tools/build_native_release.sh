#!/bin/bash
# macOS package path: the standard package builds the default WebGPU host,
# bundles the pinned shared wgpu-native runtime, and validates a presented
# frame. --sdl-gpu (or --renderer=sdl-gpu) keeps the explicit SDL_GPU override.
set -e

usage() {
	cat >&2 <<'EOF'
Usage: build_native_release.sh [--odin PATH] [--metadata package.json] \
  [--app DIRECTORY] [--sdl-linkage static|shared] [--output DIRECTORY] \
  [--renderer webgpu|sdl-gpu] [--sdl-gpu] \
  [--webgpu] [--wgpu-linkage static|shared] \
  [--accesskit-linkage static|shared] \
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
WEBGPU=1
WGPU_LINKAGE=shared
ACCESSKIT_LINKAGE=static
ODIN_ARGS=()
RENDERER_VALUE=
while [ "$#" -gt 0 ]; do
	case "$1" in
		--odin) [ "$#" -ge 2 ] || { usage; exit 2; }; ODIN_ARG=$2; shift 2 ;;
		--app) [ "$#" -ge 2 ] || { usage; exit 2; }; APP_ARG=$2; shift 2 ;;
		--metadata) [ "$#" -ge 2 ] || { usage; exit 2; }; METADATA=$2; shift 2 ;;
		--sdl-linkage) [ "$#" -ge 2 ] || { usage; exit 2; }; SDL_LINKAGE=$2; shift 2 ;;
		--output) [ "$#" -ge 2 ] || { usage; exit 2; }; OUTPUT=$2; shift 2 ;;
		--webgpu) WEBGPU=1; shift ;;
		--renderer) [ "$#" -ge 2 ] || { usage; exit 2; }; RENDERER_VALUE=$2; shift 2 ;;
		--renderer=*) RENDERER_VALUE=${1#--renderer=}; shift ;;
		--sdl-gpu) WEBGPU=0; shift ;;
		--wgpu-linkage) [ "$#" -ge 2 ] || { usage; exit 2; }; WGPU_LINKAGE=$2; shift 2 ;;
		--accesskit-linkage) [ "$#" -ge 2 ] || { usage; exit 2; }; ACCESSKIT_LINKAGE=$2; shift 2 ;;
		--smoke-test) SMOKE=1; shift ;;
		--skip-smoke-test) SMOKE=0; shift ;;
		--) shift; ODIN_ARGS=("$@"); break ;;
		*) usage; exit 2 ;;
	esac
done
case "$RENDERER_VALUE" in
	'') ;;
	webgpu|web-gpu|gpu) WEBGPU=1 ;;
	sdl-gpu|sdl_gpu|sdlgpu|native) WEBGPU=0 ;;
	*) echo "Unknown renderer '$RENDERER_VALUE'; use webgpu or sdl-gpu." >&2; usage; exit 2 ;;
esac
RENDERER_DEFINES=()
if [ "$WEBGPU" -eq 0 ]; then RENDERER_DEFINES=(-define:ALICORN_RENDERER=sdl_gpu); fi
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
if [ "$WEBGPU" -eq 1 ] && [ "$ACCESSKIT_LINKAGE" = shared ] && [ "$SDL_LINKAGE" != shared ]; then
	echo 'Shared AccessKit packaging currently requires --sdl-linkage shared.' >&2
	exit 2
fi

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
WGPU_RUNTIME=
WGPU_STATIC_LIBRARY=
WGPU_LIB_DIRECTORY=
ACCESSKIT_RUNTIME=
ACCESSKIT_DEFINES=()
ACCESSKIT_BINDING_ROOT=$(alicorn_accesskit_binding_root)
if [ "$WEBGPU" -eq 1 ]; then
	case "$(uname -m)" in
		arm64|aarch64) WGPU_ARCH=aarch64 ;;
		x86_64) WGPU_ARCH=x86_64 ;;
		*) echo "Unsupported macOS WebGPU architecture: $(uname -m)" >&2; exit 1 ;;
	esac
	# Homebrew's odin is a wrapper outside its distribution, so ask it.
	ODIN_ROOT_DIRECTORY=$("$ODIN" root)
	case "$WGPU_ARCH" in
		aarch64) ALICORN_WGPU_PLATFORM=macos-aarch64 ;;
		x86_64) ALICORN_WGPU_PLATFORM=macos-aarch64 ;;
		*) echo "Unsupported macOS WebGPU architecture: $WGPU_ARCH" >&2; exit 1 ;;
	esac
	WGPU_PACKAGE=$(alicorn_wgpu_native_resolve "${ODIN_ROOT_DIRECTORY%/}" "$ALICORN_WGPU_PLATFORM") || exit 1
	WGPU_LIB_DIRECTORY="$WGPU_PACKAGE/lib"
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
		# The pinned binding imports libaccesskit.dylib under this define.
		ACCESSKIT_RUNTIME=$(alicorn_accesskit_shared_runtime_library)
		ACCESSKIT_LIBRARY_DIRECTORY=$(alicorn_accesskit_shared_library_directory)
		ACCESSKIT_DEFINES=(-define:ACCESSKIT_SHARED=true)
	fi
else
	# The ordinary package path retains the static release link contract.
	ALICORN_DARWIN_STATIC_WGPU=1
	export ALICORN_DARWIN_STATIC_WGPU
fi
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
ACCESSKIT_ROOT="$(alicorn_accesskit_cache_root)/accesskit-c-0.23.1"
if [ "$ACCESSKIT_LINKAGE" = shared ]; then
	ACCESSKIT_LINK_FLAGS=
	# The dylib is loaded at process startup and bundled below. Static
	# AccessKit linker flags would reintroduce duplicate Rust runtime symbols.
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
	build "$APP_PACKAGE" "-collection:alicorn=$REPO_ROOT" "-out:$BUILT" "${ACCESSKIT_DEFINES[@]}" "${RENDERER_DEFINES[@]}" "${RELEASE_ARGS[@]}" "${ODIN_ARGS[@]}"

# The shared wgpu-native development link adds an absolute SDK rpath. The
# package stages that exact dylib into Frameworks; remove the development-only
# path before adding the bundle-relative @executable_path rpath.
if [ "$WEBGPU" -eq 1 ] && [ "$WGPU_LINKAGE" = shared ]; then
	if ! otool -l "$BUILT" | grep -F "path $WGPU_LIB_DIRECTORY " >/dev/null; then
		echo "Expected WebGPU SDK rpath missing from packaged executable: $WGPU_LIB_DIRECTORY" >&2
		exit 1
	fi
	install_name_tool -delete_rpath "$WGPU_LIB_DIRECTORY" "$BUILT"
fi

# Fail fast if the shared build/test selection leaks any developer-machine
# rpath into a package. tools/package_macos.py audits the finished bundle too.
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
	--accesskit-binding-license "$ACCESSKIT_BINDING_ROOT/LICENSE"
)
case "$OUTPUT" in
	/*) PACKAGE_ARGS+=(--output "$OUTPUT") ;;
	*) PACKAGE_ARGS+=(--output "$CALLER_DIR/$OUTPUT") ;;
esac
if [ -n "$SDL_RUNTIME" ]; then PACKAGE_ARGS+=(--sdl-runtime "$SDL_RUNTIME"); fi
if [ -n "$SDL_RUNTIME" ]; then PACKAGE_ARGS+=(--sdl-runtime-provider pinned-source); fi
if [ "$WEBGPU" -eq 1 ]; then
	PACKAGE_ARGS+=(--smoke-validation webgpu-first-present)
	WGPU_LICENSE_ROOT="$WGPU_PACKAGE/licenses"
	PACKAGE_ARGS+=(--wgpu-license-apache "$WGPU_LICENSE_ROOT/LICENSE-APACHE.txt")
	PACKAGE_ARGS+=(--wgpu-license-mit "$WGPU_LICENSE_ROOT/LICENSE-MIT.txt")
	if [ -f "$WGPU_LICENSE_ROOT/THIRD-PARTY-NOTICES.md" ]; then
		PACKAGE_ARGS+=(--wgpu-third-party-notices "$WGPU_LICENSE_ROOT/THIRD-PARTY-NOTICES.md")
	fi
	if [ -f "$WGPU_LICENSE_ROOT/notices.json" ]; then
		PACKAGE_ARGS+=(--wgpu-notices-json "$WGPU_LICENSE_ROOT/notices.json")
	fi
	WGPU_SIDECAR="$WGPU_PACKAGE/alicorn-resolution.json"
	if [ -f "$WGPU_SIDECAR" ]; then
		WGPU_FLAT=$(mktemp "${TMPDIR:-/tmp}/alicorn-wgpu-sidecar.XXXXXX")
		awk -f "$REPO_ROOT/tools/wgpu_native_manifest.awk" "$WGPU_SIDECAR" > "$WGPU_FLAT"
		WGPU_SUPPLIER=$(alicorn_wgpu_native_flat_get "$WGPU_FLAT" supplier)
		WGPU_VARIANT=$(alicorn_wgpu_native_flat_get "$WGPU_FLAT" variant)
		WGPU_RELEASE=$(alicorn_wgpu_native_flat_get "$WGPU_FLAT" release)
		WGPU_SOURCE_REVISION=$(alicorn_wgpu_native_flat_get "$WGPU_FLAT" sourceRevision)
		WGPU_BINARY_SHA=$(alicorn_wgpu_native_flat_get "$WGPU_FLAT" binary.sha256)
		PACKAGE_ARGS+=(--wgpu-supplier "$WGPU_SUPPLIER" --wgpu-variant "$WGPU_VARIANT" --wgpu-release "$WGPU_RELEASE" --wgpu-source-revision "$WGPU_SOURCE_REVISION" --wgpu-binary-sha256 "$WGPU_BINARY_SHA")
		WGPU_PATCH_INDEX=0
		while :; do
			WGPU_PATCH_FILE=$(alicorn_wgpu_native_flat_get "$WGPU_FLAT" "patches[$WGPU_PATCH_INDEX].file")
			[ -n "$WGPU_PATCH_FILE" ] || break
			WGPU_PATCH_SHA=$(alicorn_wgpu_native_flat_get "$WGPU_FLAT" "patches[$WGPU_PATCH_INDEX].sha256")
			PACKAGE_ARGS+=(--wgpu-patch "$WGPU_PATCH_FILE=$WGPU_PATCH_SHA")
			WGPU_PATCH_INDEX=$((WGPU_PATCH_INDEX + 1))
		done
		rm -f "$WGPU_FLAT"
	fi
	if [ "$WGPU_LINKAGE" = shared ]; then
		PACKAGE_ARGS+=(--wgpu-runtime "$WGPU_RUNTIME")
	else
		PACKAGE_ARGS+=(--wgpu-static-library "$WGPU_STATIC_LIBRARY")
	fi
	if [ "$ACCESSKIT_LINKAGE" = shared ]; then PACKAGE_ARGS+=(--private-library "$ACCESSKIT_RUNTIME"); fi
else
	PACKAGE_ARGS+=(--smoke-validation sdl-first-frame)
fi
if [ "$SMOKE" -eq 1 ]; then PACKAGE_ARGS+=(--smoke-test); fi
python3 "${PACKAGE_ARGS[@]}"
