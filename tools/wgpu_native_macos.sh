#!/bin/sh

# Relocatability contract for distributed macOS wgpu-native dylibs.
#
# Cargo records the absolute build-tree path as the dylib's LC_ID_DYLIB unless
# it is rewritten. Consumers then link that path instead of @rpath, so the
# distributed library only loads on the machine that built it. Publication
# sets the install name to @rpath/libwgpu_native.dylib and this file audits the
# distributed binary (and every installed copy) for the same fail-fast policy
# the packaged executable uses for LC_RPATH.

alicorn_wgpu_macos_dylib_id() {
	otool -l "$1" | awk '
		$1 == "cmd" && $2 == "LC_ID_DYLIB" { expect = 1; next }
		expect && $1 == "name" { print $2; expect = 0; exit }
	'
}

alicorn_wgpu_macos_dylib_rpaths() {
	otool -l "$1" | awk '
		$1 == "cmd" && $2 == "LC_RPATH" { expect = 1; next }
		expect && $1 == "path" { print $2; expect = 0 }
	'
}

alicorn_wgpu_macos_dylib_audit() {
	library=$1
	[ -f "$library" ] || { echo "Missing macOS wgpu-native dylib: $library" >&2; return 1; }
	id=$(alicorn_wgpu_macos_dylib_id "$library")
	if [ "$id" != "@rpath/libwgpu_native.dylib" ]; then
		echo "Distributed macOS wgpu-native dylib must have install name @rpath/libwgpu_native.dylib; got '$id' ($library)." >&2
		return 1
	fi
	rpaths=$(alicorn_wgpu_macos_dylib_rpaths "$library")
	if [ -n "$rpaths" ]; then
		bad=$(printf '%s\n' "$rpaths" | grep -Ev '^(@executable_path|@loader_path|/usr/lib|/System/Library)(/|$)' || true)
		if [ -n "$bad" ]; then
			echo 'Distributed macOS wgpu-native dylib embeds a non-standard LC_RPATH:' >&2
			printf '%s\n' "$bad" >&2
			return 1
		fi
	fi
	dependencies=$(otool -L "$library" | tail -n +2 | sed -e 's/^[[:space:]]*//' -e 's/ (compatibility version.*//')
	if [ -n "$dependencies" ]; then
		bad=$(printf '%s\n' "$dependencies" | grep -Ev '^(@rpath|@executable_path|@loader_path|/usr/lib|/System/Library)(/|$)' || true)
		if [ -n "$bad" ]; then
			echo 'Distributed macOS wgpu-native dylib depends on a non-relocatable path:' >&2
			printf '%s\n' "$bad" >&2
			return 1
		fi
	fi
	return 0
}

# Rewrite a freshly built dylib before packaging. Any rpath under the build
# root is removed; anything still non-standard fails fast (never ships).
alicorn_wgpu_macos_dylib_normalize() {
	library=$1
	build_root=$2
	install_name_tool -id @rpath/libwgpu_native.dylib "$library" || return 1
	rpaths=$(alicorn_wgpu_macos_dylib_rpaths "$library")
	if [ -n "$rpaths" ]; then
		while IFS= read -r rpath; do
			[ -n "$rpath" ] || continue
			case "$rpath" in
				"$build_root"|"$build_root"/*)
					install_name_tool -delete_rpath "$rpath" "$library" || return 1
					;;
			esac
		done <<EOF
$rpaths
EOF
	fi
	alicorn_wgpu_macos_dylib_audit "$library" || return 1
	# install_name_tool invalidates the linker's ad-hoc signature; re-sign so
	# Apple Silicon dyld accepts the relocated library.
	codesign --force --sign - --timestamp=none "$library" || return 1
}
