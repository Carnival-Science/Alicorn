#!/usr/bin/env bash
set -eo pipefail
SCRIPT_DIR=$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")" && pwd -P)
if [ "$(uname -s)" != Darwin ]; then
	echo 'The existing native package helper currently supports macOS. Use the platform packaging tools on Windows; Linux has no audited bundle format yet.' >&2
	exit 2
fi
if [ "$#" -eq 1 ] && { [ "$1" = '--help' ] || [ "$1" = '-h' ]; }; then
	cat <<'EOF'
Usage: tools/package.sh APP_DIRECTORY [--metadata package.json] [--odin PATH]
       [--output DIRECTORY] [--sdl-linkage static|shared] [--renderer webgpu|sdl-gpu]
       [--sdl-gpu] [--smoke-test] [--skip-smoke-test]
       [-- ODIN-ARG ...]

Builds and bundles a native macOS application using Alicorn's pinned SDL
packaging path. The default is the shared WebGPU host with the bundled
wgpu-native runtime; --sdl-gpu (or --renderer=sdl-gpu) selects the explicit
SDL_GPU development override. APP_DIRECTORY must contain main.odin and
package.json, unless --metadata supplies a package descriptor.
EOF
	exit 0
fi
[ "$#" -ge 1 ] || { echo 'Usage: tools/package.sh APP_DIRECTORY [packaging options]' >&2; exit 2; }
APP=$1
shift
exec bash "$SCRIPT_DIR/build_native_release.sh" --app "$APP" "$@"
