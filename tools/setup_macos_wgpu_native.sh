#!/bin/sh

# Install the native library paired with Odin's pinned vendor:wgpu bindings.
set -eu

if [ "$#" -ne 1 ]; then
	echo "Usage: sh tools/setup_macos_wgpu_native.sh /absolute/path/to/odin-root" >&2
	exit 2
fi

odin_root=$1
case "$odin_root" in
	/*) ;;
	*) echo 'Odin root must be an absolute path.' >&2; exit 2 ;;
esac
if [ "$(uname -s)" != Darwin ] || [ "$(uname -m)" != arm64 ]; then
	echo 'This bootstrap currently supports the macOS arm64 CI target only.' >&2
	exit 1
fi
if [ ! -f "$odin_root/vendor/wgpu/wgpu.odin" ]; then
	echo "Odin vendor:wgpu package not found under '$odin_root'." >&2
	exit 1
fi

SCRIPT_DIR=$(CDPATH='' cd -- "$(dirname -- "$0")" && pwd -P)
REPO_ROOT=$(CDPATH='' cd -- "$SCRIPT_DIR/.." && pwd -P)
. "$SCRIPT_DIR/common.sh"
. "$SCRIPT_DIR/wgpu_native_macos.sh"

# Deterministic resolution from dependencies/wgpu-native-dist.json. Official
# upstream releases win when the manifest capability gate says they contain the
# required fixes; otherwise the pinned Alicorn overlay is verified and staged.
destination=$(alicorn_wgpu_native_resolve "$odin_root" macos-aarch64)
if [ ! -f "$destination/lib/libwgpu_native.a" ] || [ ! -f "$destination/lib/libwgpu_native.dylib" ]; then
	echo 'Pinned wgpu-native archive is missing libwgpu_native.a or libwgpu_native.dylib required for shared WebGPU packaging.' >&2
	exit 1
fi
# The shared dylib must be relocatable: @rpath install name and no absolute
# build-directory search paths. Reject a broken pin before a consumer links it.
alicorn_wgpu_macos_dylib_audit "$destination/lib/libwgpu_native.dylib"
echo "Installed verified wgpu-native at $destination"
