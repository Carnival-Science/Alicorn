#!/bin/sh
# Stage the two repaired apps and the portable example for a local browser.
set -eu

here=$(CDPATH='' cd -- "$(dirname -- "$0")" && pwd -P)
root=$(CDPATH='' cd -- "$here/../../.." && pwd -P)
. "$root/tools/common.sh"
odin=$(alicorn_resolve_odin "${1-}")
stage=$root/out/issue-308-remediation-web

sh "$root/examples/21_portable_lifetime/build.sh" --odin "$odin"
assets=$root/examples/21_portable_lifetime/out/web
mkdir -p "$stage/portable"
cp "$assets/index.html" "$assets/"*.js "$assets/app.wasm" "$stage/portable"

for variant in a b; do
	case "$variant" in
		a) source=$here/condition-a/maintained ;;
		b) source=$here/condition-b ;;
	esac
	mkdir -p "$stage/$variant"
	cp "$assets/index.html" "$assets/"*.js "$stage/$variant"
	"$odin" build "$source" "-collection:alicorn=$root" -target:js_wasm32 \
		-o:size "-out:$stage/$variant/app.wasm" -extra-linker-flags:--export-table
done
printf 'Serve %s on 127.0.0.1 to run the three browser applications.\n' "$stage"
