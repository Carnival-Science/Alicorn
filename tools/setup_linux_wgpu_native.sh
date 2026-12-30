#!/bin/sh

# Install the Linux x64 wgpu-native archive paired with Odin's pinned bindings.
set -eu

if [ "$#" -ne 1 ]; then
	echo "Usage: sh tools/setup_linux_wgpu_native.sh /absolute/path/to/odin-root" >&2
	exit 2
fi
odin_root=$1
case "$odin_root" in
	/*) ;;
	*) echo 'Odin root must be an absolute path.' >&2; exit 2 ;;
esac
if [ "$(uname -s)" != Linux ] || [ "$(uname -m)" != x86_64 ]; then
	echo 'This wgpu-native bootstrap currently supports Linux x86_64 only.' >&2
	exit 1
fi
if [ ! -f "$odin_root/vendor/wgpu/wgpu.odin" ]; then
	echo "Odin vendor:wgpu package not found under '$odin_root'." >&2
	exit 1
fi

SCRIPT_DIR=$(CDPATH='' cd -- "$(dirname -- "$0")" && pwd -P)
REPO_ROOT=$(CDPATH='' cd -- "$SCRIPT_DIR/.." && pwd -P)
. "$SCRIPT_DIR/common.sh"

# Deterministic resolution from dependencies/wgpu-native-dist.json. Official
# upstream releases win when the manifest capability gate says they contain the
# required fixes; otherwise the pinned Alicorn overlay is verified and staged.
destination=$(alicorn_wgpu_native_resolve "$odin_root" linux-x86_64-gnu)
if [ ! -f "$destination/lib/libwgpu_native.a" ] && [ ! -f "$destination/lib/libwgpu_native.so" ]; then
	echo 'Could not install libwgpu_native.so into Odin vendor:wgpu.' >&2
	exit 1
fi
echo "Installed verified wgpu-native at $destination"
