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
       [--output DIRECTORY] [--sdl-linkage static|shared] [--smoke-test]
       [--skip-smoke-test]
       [-- ODIN-ARG ...]

Builds and bundles a native macOS SDL_GPU application using Alicorn's pinned
SDL packaging path. APP_DIRECTORY must contain main.odin and package.json,
unless --metadata supplies a package descriptor.
EOF
	exit 0
fi
[ "$#" -ge 1 ] || { echo 'Usage: tools/package.sh APP_DIRECTORY [packaging options]' >&2; exit 2; }
APP=$1
shift
for argument in "$@"; do
	case "$argument" in
		--webgpu|-define:WGPU_SHARED=true|-define:WGPU_SHARED=True|-define:WGPU_SHARED=TRUE)
			echo 'The consumer package wrapper currently packages SDL_GPU applications. Use the WebGPU-aware native release helper for WebGPU packages.' >&2
			exit 2
			;;
	esac
done
exec bash "$SCRIPT_DIR/build_native_release.sh" --app "$APP" "$@"
