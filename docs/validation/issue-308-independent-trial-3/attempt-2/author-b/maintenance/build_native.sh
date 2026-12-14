#!/bin/sh
set -eu
cd -- "$(dirname -- "$0")"
app_root=$(pwd -P)
alicorn_root="$app_root/vendor/alicorn"

# The vendored bootstrap roots its cache beside the dependency pin.
# Give it a copy of the pin in build/ so the source archive stays read-only.
REPO_ROOT="$app_root/build/native-deps"
mkdir -p "$REPO_ROOT/dependencies"
cp "$alicorn_root/dependencies/odin-accesskit.json" "$REPO_ROOT/dependencies/"
. "$alicorn_root/tools/accesskit.sh"
binding=$(alicorn_accesskit_binding_root)
flags=$(alicorn_accesskit_linker_flags)
library=$(alicorn_accesskit_library_directory)
if [ "$(uname -s)" = Darwin ]; then
    sdl_lib=$(pkg-config --variable=libdir sdl3)
    flags="$flags -L$sdl_lib -Wl,-rpath,$sdl_lib"
fi
case "${1-}" in
    "") command=build; output=build/app ;;
    test) command=test; output=build/app-tests; shift ;;
    *) echo "Usage: $0 [test [Odin test flags…]]" >&2; exit 2 ;;
esac
"${ALICORN_ODIN:-odin}" "$command" . "-out:$output" \
    "-collection:alicorn=$alicorn_root" "-collection:accesskit=$binding" \
    "-collection:accesskit_c=$library" "-extra-linker-flags:$flags" "$@"
