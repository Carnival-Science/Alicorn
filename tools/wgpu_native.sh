#!/bin/sh

# Deterministic wgpu-native distribution resolution for macOS and Linux.
#
# The checked-in dependencies/wgpu-native-dist.json manifest decides the
# supplier (official release when its capability gate is satisfied, otherwise
# the pinned Alicorn overlay) and records every archive and binary SHA-256.
# Resolution never lists upstream releases or discovers newer versions.
#
# Resolution order:
#   1. official release if its capabilities cover resolution.requiredCapabilities;
#   2. the preferred Alicorn overlay variant otherwise.
# The verified package is cached under .deps/wgpu-native (or
# ALICORN_CACHE_DIR/wgpu-native) and staged into Odin's vendor/wgpu/lib path.
# Repeated builds and offline rebuilds use the verified vendor copy or cache.
# Rust, Cargo and LLVM are only needed by tools/build_wgpu_native.*.

alicorn_wgpu_native_platform() {
	case "$(uname -s):$(uname -m)" in
		Linux:x86_64) printf '%s\n' linux-x86_64-gnu ;;
		Darwin:arm64) printf '%s\n' macos-aarch64 ;;
		MINGW*:x86_64|MSYS*:x86_64|CYGWIN*:x86_64) printf '%s\n' windows-x86_64 ;;
		*) echo "Unsupported wgpu-native platform $(uname -s) $(uname -m)." >&2; return 1 ;;
	esac
}

alicorn_wgpu_native_manifest_path() {
	if [ -n "${ALICORN_WGPU_NATIVE_MANIFEST:-}" ]; then
		case "$ALICORN_WGPU_NATIVE_MANIFEST" in
			/*) ;;
			*) echo "ALICORN_WGPU_NATIVE_MANIFEST must be an absolute path: $ALICORN_WGPU_NATIVE_MANIFEST" >&2; return 1 ;;
		esac
		[ -f "$ALICORN_WGPU_NATIVE_MANIFEST" ] || { echo "ALICORN_WGPU_NATIVE_MANIFEST does not exist: $ALICORN_WGPU_NATIVE_MANIFEST" >&2; return 1; }
		printf '%s\n' "$ALICORN_WGPU_NATIVE_MANIFEST"
		return 0
	fi
	manifest="$REPO_ROOT/dependencies/wgpu-native-dist.json"
	[ -f "$manifest" ] || { echo "wgpu-native distribution manifest is missing: $manifest" >&2; return 1; }
	printf '%s\n' "$manifest"
}

alicorn_wgpu_native_cache_root() {
	if [ -z "${ALICORN_CACHE_DIR:-}" ]; then
		printf '%s\n' "$REPO_ROOT/.deps/wgpu-native"
		return 0
	fi
	case "$ALICORN_CACHE_DIR" in
		/*) printf '%s\n' "${ALICORN_CACHE_DIR%/}/wgpu-native" ;;
		*) echo "ALICORN_CACHE_DIR must be an absolute path: $ALICORN_CACHE_DIR" >&2; return 1 ;;
	esac
}

alicorn_wgpu_native_vendor_relative() {
	case "$1" in
		windows-x86_64) printf '%s\n' vendor/wgpu/lib/wgpu-windows-x86_64-msvc-release ;;
		linux-x86_64-gnu) printf '%s\n' vendor/wgpu/lib/wgpu-linux-x86_64-release ;;
		macos-aarch64) printf '%s\n' vendor/wgpu/lib/wgpu-macos-aarch64-release ;;
		*) echo "Unsupported wgpu-native platform '$1'." >&2; return 1 ;;
	esac
}

alicorn_wgpu_native_sha256_file() {
	if command -v sha256sum >/dev/null 2>&1; then
		sha256sum "$1" | awk '{print $1}'
	else
		shasum -a 256 "$1" | awk '{print $1}'
	fi
}

alicorn_wgpu_native_assert_pin() {
	case "$1" in
		*[!0-9a-f]*|'') echo "$2 must be a lowercase 64-digit SHA-256 pin; got '$1'." >&2; return 1 ;;
	esac
	[ "${#1}" -eq 64 ] || { echo "$2 must be a lowercase 64-digit SHA-256 pin; got '$1'." >&2; return 1; }
}

alicorn_wgpu_native_flat_get() {
	awk -F '\t' -v path="$2" '$1 == path { print $2; found = 1; exit } END { if (!found) exit 0 }' "$1"
}

alicorn_wgpu_native_notice_name() {
	leaf=${1##*/}
	case "$leaf" in
		LICENSE-APACHE.txt) printf '%s\n' wgpu-native-LICENSE-APACHE.txt ;;
		LICENSE-MIT.txt) printf '%s\n' wgpu-native-LICENSE-MIT.txt ;;
		THIRD-PARTY-NOTICES.md) printf '%s\n' wgpu-native-THIRD-PARTY-NOTICES.md ;;
		notices.json) printf '%s\n' wgpu-native-notices.json ;;
		*) printf '%s\n' "wgpu-native-$leaf" ;;
	esac
}

# Resolve and install the pinned wgpu-native package for an Odin root.
# Sets ALICORN_WGPU_NATIVE_* variables for callers in the same shell process.
alicorn_wgpu_native_resolve() (
	set -eu
	odin_root=${1-}
	platform=${2-}
	[ -n "$odin_root" ] || { echo 'Usage: alicorn_wgpu_native_resolve /absolute/odin-root' >&2; exit 2; }
	case "$odin_root" in /*) ;; *) echo 'Odin root must be an absolute path.' >&2; exit 2 ;; esac
	odin_root=${odin_root%/}
	[ -f "$odin_root/vendor/wgpu/wgpu.odin" ] || { echo "Odin vendor:wgpu package not found under '$odin_root'." >&2; exit 1; }
	[ -n "$platform" ] || platform=$(alicorn_wgpu_native_platform)
	manifest=$(alicorn_wgpu_native_manifest_path)
	[ -d "$REPO_ROOT/.git" ] || [ -f "$REPO_ROOT/dependencies/wgpu-native-dist.json" ] || { echo "Alicorn checkout not found at '$REPO_ROOT'." >&2; exit 1; }

	flat=$(mktemp "${TMPDIR:-/tmp}/alicorn-wgpu-manifest.XXXXXX")
	temp_archive=''
	extract=''
	trap 'rm -f "$flat" ${temp_archive:+"$temp_archive"}; [ -z "$extract" ] || rm -rf "$extract"' 0 1 2 15
	awk -f "$REPO_ROOT/tools/wgpu_native_manifest.awk" "$manifest" > "$flat"

	schema=$(alicorn_wgpu_native_flat_get "$flat" schemaVersion)
	[ "$schema" = 1 ] || { echo "Unsupported wgpu-native manifest schemaVersion '$schema'." >&2; exit 1; }
	preference=$(alicorn_wgpu_native_flat_get "$flat" resolution.preference)
	[ "$preference" = official-when-capable ] || { echo "Unsupported wgpu-native resolution preference '$preference'." >&2; exit 1; }

	cap_count=0
	official_capable=1
	while :; do
		cap=$(alicorn_wgpu_native_flat_get "$flat" "resolution.requiredCapabilities[$cap_count]")
		[ -n "$cap" ] || break
		if [ "$(alicorn_wgpu_native_flat_get "$flat" "official.capabilities.$cap")" != true ]; then
			official_capable=0
		fi
		cap_count=$((cap_count + 1))
	done
	[ "$cap_count" -gt 0 ] || { echo 'wgpu-native manifest lists no requiredCapabilities.' >&2; exit 1; }

	upstream_tag=$(alicorn_wgpu_native_flat_get "$flat" upstream.tag)
	upstream_revision=$(alicorn_wgpu_native_flat_get "$flat" upstream.revision)
	if [ "$official_capable" = 1 ]; then
		supplier=official
		variant=official
		base="official.platforms.$platform"
		release=$(alicorn_wgpu_native_flat_get "$flat" official.tag)
	else
		supplier=alicorn-overlay
		variant=$(alicorn_wgpu_native_flat_get "$flat" resolution.preferredVariant)
		[ -n "$variant" ] || { echo 'wgpu-native manifest does not name a preferredVariant.' >&2; exit 1; }
		c_index=0
		while :; do
			cap=$(alicorn_wgpu_native_flat_get "$flat" "resolution.requiredCapabilities[$c_index]")
			[ -n "$cap" ] || break
			if [ "$(alicorn_wgpu_native_flat_get "$flat" "variants.$variant.capabilities.$cap")" != true ]; then
				echo "wgpu-native variant '$variant' does not provide required capability '$cap'." >&2
				exit 1
			fi
			c_index=$((c_index + 1))
		done
		base="variants.$variant.platforms.$platform"
		release=$(alicorn_wgpu_native_flat_get "$flat" release)
	fi

	status=$(alicorn_wgpu_native_flat_get "$flat" "$base.status")
	url=$(alicorn_wgpu_native_flat_get "$flat" "$base.url")
	archive_sha=$(alicorn_wgpu_native_flat_get "$flat" "$base.archiveSha256")
	binary=$(alicorn_wgpu_native_flat_get "$flat" "$base.binary")
	binary_sha=$(alicorn_wgpu_native_flat_get "$flat" "$base.binarySha256")
	source_revision=$(alicorn_wgpu_native_flat_get "$flat" "$base.sourceRevision")
	notice_source=$(alicorn_wgpu_native_flat_get "$flat" official.noticeSource)

	if [ "$status" != published ] || [ -z "$archive_sha" ] || [ -z "$binary_sha" ]; then
		echo "wgpu-native $supplier entry for $platform ($variant) is pending independent verification in $manifest; a published release asset and pinned SHA-256 pins are required. No dynamic upstream lookup is permitted." >&2
		exit 1
	fi
	alicorn_wgpu_native_assert_pin "$archive_sha" archiveSha256
	alicorn_wgpu_native_assert_pin "$binary_sha" binarySha256
	[ -n "$url" ] || { echo "Selected wgpu-native entry has no archive URL." >&2; exit 1; }
	[ -n "$binary" ] || { echo "Selected wgpu-native entry has no binary path." >&2; exit 1; }
	[ -n "$source_revision" ] || source_revision=$upstream_revision

	patches=''
	pi=0
	while :; do
		pfile=$(alicorn_wgpu_native_flat_get "$flat" "$base.patches[$pi].file")
		[ -n "$pfile" ] || break
		psha=$(alicorn_wgpu_native_flat_get "$flat" "$base.patches[$pi].sha256")
		alicorn_wgpu_native_assert_pin "$psha" "patch $pfile"
		if [ -n "$patches" ]; then patches="$patches
$pfile|$psha"; else patches="$pfile|$psha"; fi
		pi=$((pi + 1))
	done

	licenses=''
	li=0
	while :; do
		license=$(alicorn_wgpu_native_flat_get "$flat" "$base.licenses[$li]")
		[ -n "$license" ] || break
		if [ -n "$licenses" ]; then licenses="$licenses
$license"; else licenses="$license"; fi
		li=$((li + 1))
	done
	[ -n "$licenses" ] || { echo "Selected wgpu-native entry lists no license notices." >&2; exit 1; }

	destination="$odin_root/$(alicorn_wgpu_native_vendor_relative "$platform")"
	destination_binary="$destination/$binary"

	write_sidecar() {
		stage_dir=$1
		{
			printf '{\n'
			printf '  "schemaVersion": 1,\n'
			printf '  "supplier": "%s",\n' "$supplier"
			printf '  "variant": "%s",\n' "$variant"
			printf '  "release": "%s",\n' "$release"
			printf '  "upstreamTag": "%s",\n' "$upstream_tag"
			printf '  "sourceRevision": "%s",\n' "$source_revision"
			printf '  "patches": ['
			if [ -n "$patches" ]; then
				printf '\n'
				first=1
				printf '%s\n' "$patches" | while IFS='|' read -r pfile psha; do
					if [ "$first" -eq 1 ]; then first=0; else printf ',\n'; fi
					printf '    { "file": "%s", "sha256": "%s" }' "$pfile" "$psha"
				done
				printf '\n  '
			fi
			printf '],\n'
			printf '  "archive": { "url": "%s", "sha256": "%s" },\n' "$url" "$archive_sha"
			printf '  "binary": { "path": "%s", "sha256": "%s" },\n' "$binary" "$binary_sha"
			printf '  "licenseDirectory": "licenses",\n'
			printf '  "licenses": ['
			first=1
			printf '%s\n' "$licenses" | while IFS= read -r license; do
				if [ "$first" -eq 1 ]; then first=0; else printf ', '; fi
				printf '"%s"' "$license"
			done
			printf ']\n'
			printf '}\n'
		} > "$stage_dir/alicorn-resolution.json"
	}

	if [ -f "$destination_binary" ] && [ "$(alicorn_wgpu_native_sha256_file "$destination_binary")" = "$binary_sha" ]; then
		while IFS= read -r license; do
			[ -s "$destination/$license" ] || { echo "Installed wgpu-native package at '$destination' is missing pinned notice '$license'." >&2; exit 1; }
		done <<EOF
$licenses
EOF
		write_sidecar "$destination"
		printf '%s\n' "$destination"
		return 0
	fi

	if [ "$supplier" = official ]; then cache_label="official-$upstream_tag"; else cache_label="overlay-$variant"; fi
	cache_root=$(alicorn_wgpu_native_cache_root)
	cache_entry="$cache_root/$cache_label/$platform/$archive_sha"
	archive_path="$cache_entry/archive.zip"
	package_path="$cache_entry/package"

	archive_valid() {
		[ -f "$archive_path" ] && [ "$(alicorn_wgpu_native_sha256_file "$archive_path")" = "$archive_sha" ]
	}
	if ! archive_valid; then
		if [ -f "$archive_path" ]; then
			if [ "${ALICORN_OFFLINE:-}" = 1 ]; then
				echo "Cached wgpu-native archive failed its pinned SHA-256 check while offline: $archive_path" >&2
				exit 1
			fi
			rm -f "$archive_path"
		fi
		mkdir -p "$cache_entry"
		temp_archive="$archive_path.download.$$"
		trap 'rm -f "$flat" ${temp_archive:+"$temp_archive"}; [ -z "$extract" ] || rm -rf "$extract"' 0 1 2 15
		case "$url" in
			file://*)
				local_archive=$(printf '%s' "${url#file://}")
				[ -f "$local_archive" ] || { echo "Local wgpu-native archive not found: $local_archive" >&2; exit 1; }
				cp "$local_archive" "$temp_archive"
				;;
			/*)
				[ -f "$url" ] || { echo "Local wgpu-native archive not found: $url" >&2; exit 1; }
				cp "$url" "$temp_archive"
				;;
			https://*)
				if [ "${ALICORN_OFFLINE:-}" = 1 ]; then
					echo "wgpu-native archive is not cached and ALICORN_OFFLINE=1 forbids network access: $url. Populate .deps/wgpu-native (or ALICORN_CACHE_DIR) from a previous online run. See docs/consumer.md for the offline contract." >&2
					exit 1
				fi
				command -v curl >/dev/null 2>&1 || { echo "curl is required to download the pinned wgpu-native archive." >&2; exit 1; }
				curl --fail --location --silent --show-error --retry 3 "$url" -o "$temp_archive" || { rm -f "$temp_archive"; echo "Could not download the pinned wgpu-native archive: $url" >&2; exit 1; }
				;;
			*)
				echo "Unsupported wgpu-native archive URL '$url'; expected https:// or a local file path." >&2
				exit 1
				;;
		esac
		actual=$(alicorn_wgpu_native_sha256_file "$temp_archive")
		if [ "$actual" != "$archive_sha" ]; then
			rm -f "$temp_archive"
			echo "wgpu-native archive SHA-256 mismatch for '$url'. Expected $archive_sha; got $actual." >&2
			exit 1
		fi
		mv "$temp_archive" "$archive_path"
	fi

	if [ ! -f "$package_path/$binary" ] || [ "$(alicorn_wgpu_native_sha256_file "$package_path/$binary")" != "$binary_sha" ]; then
		rm -rf "$package_path"
		extract="$cache_entry/extract.$$"
		rm -rf "$extract"
		mkdir -p "$extract"
		trap 'rm -f "$flat" ${temp_archive:+"$temp_archive"}; [ -z "$extract" ] || rm -rf "$extract"' 0 1 2 15
		command -v unzip >/dev/null 2>&1 || { echo 'unzip is required to extract the pinned wgpu-native archive.' >&2; exit 1; }
		unzip -q "$archive_path" -d "$extract"
		match_count=0
		match=''
		while IFS= read -r candidate; do
			[ -n "$candidate" ] || continue
			match_count=$((match_count + 1))
			match=$candidate
		done <<EOF
$(find "$extract" -type f -path "*/$binary" -print)
EOF
		[ "$match_count" -eq 1 ] || { echo "Archive does not contain exactly one package root with '$binary' (found $match_count)." >&2; exit 1; }
		case "$match" in
			"$extract/$binary") package_root=$extract ;;
			*/"$binary") package_root=${match%"/$binary"} ;;
			*) echo "Could not determine package root from '$match'." >&2; exit 1 ;;
		esac
		actual=$(alicorn_wgpu_native_sha256_file "$match")
		if [ "$actual" != "$binary_sha" ]; then
			echo "wgpu-native binary SHA-256 mismatch after extraction. Expected $binary_sha; got $actual." >&2
			exit 1
		fi
		if [ "$supplier" = official ]; then
			while IFS= read -r license; do
				[ -f "$package_root/$license" ] && continue
				leaf=${license##*/}
				source_file="$REPO_ROOT/$notice_source/$leaf"
				[ -f "$source_file" ] || { echo "Official wgpu-native notice '$license' is missing from both the archive and '$REPO_ROOT/$notice_source'." >&2; exit 1; }
				mkdir -p "$(dirname "$package_root/$license")"
				cp "$source_file" "$package_root/$license"
			done <<EOF
$licenses
EOF
		fi
		while IFS= read -r license; do
			[ -s "$package_root/$license" ] || { echo "wgpu-native package is missing required notice '$license'." >&2; exit 1; }
		done <<EOF
$licenses
EOF
		mv "$package_root" "$package_path"
		rm -rf "$extract"
		extract=''
	fi

	mkdir -p "$(dirname "$destination")"
	stage="$destination.alicorn-install.$$"
	backup="$destination.alicorn-backup.$$"
	rm -rf "$stage" "$backup"
	mkdir -p "$stage"
	trap 'rm -f "$flat" ${temp_archive:+"$temp_archive"}; [ -z "$extract" ] || rm -rf "$extract"; rm -rf "$stage"; if [ -d "$backup" ] && [ ! -d "$destination" ]; then mv "$backup" "$destination"; fi' 0 1 2 15
	cp -R "$package_path/." "$stage/"
	write_sidecar "$stage"
	if [ -d "$destination" ]; then mv "$destination" "$backup"; fi
	if ! mv "$stage" "$destination"; then
		if [ -d "$backup" ] && [ ! -d "$destination" ]; then mv "$backup" "$destination"; fi
		exit 1
	fi
	rm -rf "$backup"
	if [ "$(alicorn_wgpu_native_sha256_file "$destination_binary")" != "$binary_sha" ]; then
		echo "Installed wgpu-native binary failed its pinned SHA-256 check at $destination_binary." >&2
		exit 1
	fi
	printf '%s\n' "$destination"
)
