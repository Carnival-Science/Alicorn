#!/usr/bin/env bash
# Prints what tools/build.sh would pass to Odin, and what the finished
# application needs beside it, as JSON for other build systems. build.sh sources
# this file for --print-config. The contract is docs/build-contract.md.

ALICORN_WGPU_NATIVE_VERSION=29.0.1.1

alicorn_json_string() {
	local value=$1
	case "$value" in
		*[[:cntrl:]]*) echo "A build path or argument contains a control character: $value" >&2; return 1 ;;
	esac
	value=${value//\\/\\\\}
	value=${value//\"/\\\"}
	printf '"%s"' "$value"
}

# alicorn_json_list INDENT ITEM... prints already encoded items, one per line.
alicorn_json_list() {
	local indent=$1 separator='' item
	shift
	for item in "$@"; do
		printf '%s\n%s%s' "$separator" "$indent  " "$item"
		separator=,
	done
	[ -z "$separator" ] || printf '\n%s' "$indent"
}

alicorn_config_sha256() {
	if command -v shasum >/dev/null 2>&1; then
		shasum -a 256 "$1" | awk '{print $1}'
	else
		sha256sum "$1" | awk '{print $1}'
	fi
}

alicorn_config_add_runtime() {
	local component=$1 name=$2 source=$3 hash
	hash=$(alicorn_config_sha256 "$source")
	ALICORN_CONFIG_RUNTIME+=("{\"component\": $(alicorn_json_string "$component"), \"name\": $(alicorn_json_string "$name"), \"source\": $(alicorn_json_string "$source"), \"sha256\": \"$hash\"}")
}

alicorn_config_runtime_files() {
	local libdir name wgpu extension=so
	ALICORN_CONFIG_RUNTIME=()
	libdir=$(pkg-config --variable=libdir sdl3)
	name=libSDL3.so.0
	if [ "$(uname -s)" = Darwin ]; then name=libSDL3.0.dylib; extension=dylib; fi
	if [ ! -f "$libdir/$name" ]; then
		echo "The SDL3 found through pkg-config has no shared library at $libdir/$name." >&2
		return 1
	fi
	alicorn_config_add_runtime SDL3 "$name" "$libdir/$name"
	[ "$ALICORN_APP_RENDERER" = webgpu ] || return 0
	ALICORN_CONFIG_WGPU_PACKAGE=$(alicorn_wgpu_native_resolve "$ALICORN_CONFIG_ODIN_ROOT") || return $?
	[ "$ALICORN_APP_WEBGPU" = 1 ] || return 0
	wgpu=$(alicorn_shared_wgpu_directory "$ALICORN_APP_ODIN") || return $?
	wgpu=$wgpu/libwgpu_native.$extension
	if [ ! -s "$wgpu" ]; then
		cat >&2 <<EOF
Shared wgpu-native $ALICORN_WGPU_NATIVE_VERSION was not found at $wgpu.
Install the pinned library into this Odin distribution with tools/setup_macos_wgpu_native.sh
or tools/setup_linux_wgpu_native.sh, followed by the path that \`odin root\` prints.
EOF
		return 1
	fi
	alicorn_config_add_runtime wgpu-native "libwgpu_native.$extension" "$wgpu"
}

# A notice this machine does not have is listed with a null source, so that a
# packaging script fails or decides instead of shipping without it unawares.
alicorn_config_licenses() {
	local when component name root path source encoded
	ALICORN_CONFIG_LICENSES=()
	while IFS=$'\t' read -r when component name root path; do
		case "$when" in
			all) ;;
			webgpu) [ "$ALICORN_APP_RENDERER" = webgpu ] || continue ;;
			*) continue ;;
		esac
		case "$root" in
			alicorn) source=$ALICORN_APP_ROOT/$path ;;
			accesskit) source=${ALICORN_CONFIG_ACCESSKIT_C%%/lib/*}/$path ;;
			binding) source=$ALICORN_CONFIG_BINDING/$path ;;
			odin)
				source=$ALICORN_CONFIG_ODIN_ROOT/$path
				# Homebrew keeps Odin's license above the SDK.
				[ -f "$source" ] || source=$(dirname -- "$ALICORN_CONFIG_ODIN_ROOT")/$path
				;;
			*) echo "Unknown notice root in dependencies/notices.tsv: $root" >&2; return 1 ;;
		esac
		if [ -f "$source" ]; then
			encoded=$(alicorn_json_string "$source") || return 1
		else
			echo "warning: the $component notice was not found at $source; find it before you ship the application." >&2
			encoded=null
		fi
		ALICORN_CONFIG_LICENSES+=("{\"component\": $(alicorn_json_string "$component"), \"name\": $(alicorn_json_string "$name"), \"source\": $encoded}")
	done < <(grep -v '^#' "$ALICORN_APP_ROOT/dependencies/notices.tsv")
	if [ "$ALICORN_APP_RENDERER" = webgpu ]; then
		local sidecar flat index license name source encoded
		sidecar=$ALICORN_CONFIG_WGPU_PACKAGE/alicorn-resolution.json
		flat=$(mktemp "${TMPDIR:-/tmp}/alicorn-wgpu-sidecar.XXXXXX") || return 1
		awk -f "$ALICORN_APP_ROOT/tools/wgpu_native_manifest.awk" "$sidecar" > "$flat"
		index=0
		while :; do
			license=$(alicorn_wgpu_native_flat_get "$flat" "licenses[$index]")
			[ -n "$license" ] || break
			name=$(alicorn_wgpu_native_notice_name "$license")
			source=$ALICORN_CONFIG_WGPU_PACKAGE/$license
			if [ -s "$source" ]; then
				encoded=$(alicorn_json_string "$source") || { rm -f "$flat"; return 1; }
			else
				echo "warning: the wgpu-native notice was not found at $source; find it before you ship the application." >&2
				encoded=null
			fi
			ALICORN_CONFIG_LICENSES+=("{\"component\": \"wgpu-native\", \"name\": $(alicorn_json_string "$name"), \"source\": $encoded}")
			index=$((index + 1))
		done
		rm -f "$flat"
	fi
}

alicorn_config_revision() {
	local revision
	# Only a repository of Alicorn's own: vendored source reports nothing rather
	# than the revision of the application around it.
	if [ -e "$ALICORN_APP_ROOT/.git" ] && revision=$(git -C "$ALICORN_APP_ROOT" rev-parse HEAD 2>/dev/null); then
		alicorn_json_string "$revision"
		return
	fi
	revision=$(sed -n 's/^[[:space:]]*"sourceRevision":[[:space:]]*"\([^"]*\)".*/\1/p' "$ALICORN_APP_ROOT/CONSUMER-DISTRIBUTION.json" 2>/dev/null | head -n 1) || true
	if [ -n "$revision" ]; then alicorn_json_string "$revision"; else printf null; fi
}

# Receives the Odin executable and the arguments that a build passes to it.
alicorn_print_config() {
	local odin=$1 argument value platform architecture odin_version accesskit_c_version
	local arguments=() check_arguments=() collections=() defines=() dependencies=()
	local linker_flags= wgpu_linkage
	shift
	for argument in "$@"; do
		value=$(alicorn_json_string "$argument") || return 1
		arguments+=("$value")
		case "$argument" in
			-collection:*=*)
				check_arguments+=("$value")
				argument=${argument#-collection:}
				collections+=("$(alicorn_json_string "${argument%%=*}"): $(alicorn_json_string "${argument#*=}")")
				case "${argument%%=*}" in
					accesskit) ALICORN_CONFIG_BINDING=${argument#*=} ;;
					accesskit_c) ALICORN_CONFIG_ACCESSKIT_C=${argument#*=} ;;
				esac
				;;
			-define:*=*)
				check_arguments+=("$value")
				argument=${argument#-define:}
				defines+=("$(alicorn_json_string "${argument%%=*}"): $(alicorn_json_string "${argument#*=}")")
				;;
			-extra-linker-flags:*) linker_flags=${argument#-extra-linker-flags:} ;;
		esac
	done
	ALICORN_CONFIG_ODIN_ROOT=$("$odin" root) || return $?
	ALICORN_CONFIG_ODIN_ROOT=${ALICORN_CONFIG_ODIN_ROOT%/}
	odin_version=$("$odin" version) || return $?
	odin_version=${odin_version##* version }
	alicorn_config_runtime_files || return $?
	alicorn_config_licenses || return $?

	platform=linux
	[ "$(uname -s)" != Darwin ] || platform=macos
	architecture=$(uname -m)
	case "$architecture" in aarch64) architecture=arm64 ;; amd64) architecture=x86_64 ;; esac
	accesskit_c_version=${ALICORN_CONFIG_ACCESSKIT_C%%/lib/*}
	accesskit_c_version=${accesskit_c_version##*accesskit-c-}
	dependencies+=("{\"name\": \"SDL3\", \"version\": $(alicorn_json_string "$(pkg-config --modversion sdl3)"), \"linkage\": \"shared\"}")
	dependencies+=("{\"name\": \"AccessKit\", \"version\": $(alicorn_json_string "$accesskit_c_version"), \"linkage\": \"static\"}")
	local wgpu_native_json=null supplier revision patch_items license_items flat index pfile psha
	if [ "$ALICORN_APP_RENDERER" = webgpu ]; then
		flat=$(mktemp "${TMPDIR:-/tmp}/alicorn-wgpu-sidecar.XXXXXX") || return 1
		awk -f "$ALICORN_APP_ROOT/tools/wgpu_native_manifest.awk" "$ALICORN_CONFIG_WGPU_PACKAGE/alicorn-resolution.json" > "$flat"
		local supplier_value variant release upstream_tag archive_url archive_sha binary_path binary_sha
		supplier=$(alicorn_wgpu_native_flat_get "$flat" supplier)
		variant=$(alicorn_wgpu_native_flat_get "$flat" variant)
		release=$(alicorn_wgpu_native_flat_get "$flat" release)
		upstream_tag=$(alicorn_wgpu_native_flat_get "$flat" upstreamTag)
		revision=$(alicorn_wgpu_native_flat_get "$flat" sourceRevision)
		archive_url=$(alicorn_wgpu_native_flat_get "$flat" archive.url)
		archive_sha=$(alicorn_wgpu_native_flat_get "$flat" archive.sha256)
		binary_path=$(alicorn_wgpu_native_flat_get "$flat" binary.path)
		binary_sha=$(alicorn_wgpu_native_flat_get "$flat" binary.sha256)
		patch_items=()
		index=0
		while :; do
			pfile=$(alicorn_wgpu_native_flat_get "$flat" "patches[$index].file")
			[ -n "$pfile" ] || break
			psha=$(alicorn_wgpu_native_flat_get "$flat" "patches[$index].sha256")
			patch_items+=("{\"file\": $(alicorn_json_string "$pfile"), \"sha256\": \"$psha\"}")
			index=$((index + 1))
		done
		license_items=()
		index=0
		while :; do
			local license
			license=$(alicorn_wgpu_native_flat_get "$flat" "licenses[$index]")
			[ -n "$license" ] || break
			license_items+=("$(alicorn_json_string "$license")")
			index=$((index + 1))
		done
		rm -f "$flat"
		# ALICORN_APP_WEBGPU says whether wgpu-native is the shared library.
		if [ "$ALICORN_APP_WEBGPU" = 1 ]; then wgpu_linkage=shared; else wgpu_linkage=static; fi
		dependencies+=("{\"name\": \"wgpu-native\", \"version\": \"$ALICORN_WGPU_NATIVE_VERSION\", \"linkage\": \"$wgpu_linkage\", \"supplier\": $(alicorn_json_string "$supplier"), \"sourceRevision\": $(alicorn_json_string "$revision")}")
		wgpu_native_json="{
    \"supplier\": $(alicorn_json_string "$supplier"),
    \"variant\": $(alicorn_json_string "$variant"),
    \"release\": $(alicorn_json_string "$release"),
    \"upstreamTag\": $(alicorn_json_string "$upstream_tag"),
    \"sourceRevision\": $(alicorn_json_string "$revision"),
    \"patches\": [$(alicorn_json_list '      ' "${patch_items[@]}")
    ],
    \"binary\": $(alicorn_json_string "$binary_path"),
    \"binarySha256\": $(alicorn_json_string "$binary_sha"),
    \"archive\": {
      \"url\": $(alicorn_json_string "$archive_url"),
      \"sha256\": $(alicorn_json_string "$archive_sha")
    },
    \"licenses\": [$(alicorn_json_list '      ' "${license_items[@]}")
    ]
  }"
	fi

	cat <<EOF
{
  "schemaVersion": 1,
  "target": "$platform-$architecture",
  "renderer": "$ALICORN_APP_RENDERER",
  "alicorn": {
    "root": $(alicorn_json_string "$ALICORN_APP_ROOT"),
    "revision": $(alicorn_config_revision)
  },
  "odin": {
    "executable": $(alicorn_json_string "$odin"),
    "root": $(alicorn_json_string "$ALICORN_CONFIG_ODIN_ROOT"),
    "version": $(alicorn_json_string "$odin_version"),
    "compilerArguments": [$(alicorn_json_list '    ' "${arguments[@]}")
    ],
    "checkArguments": [$(alicorn_json_list '    ' "${check_arguments[@]}")
    ],
    "collections": {$(alicorn_json_list '    ' "${collections[@]}")
    },
    "defines": {$(alicorn_json_list '    ' "${defines[@]}")
    },
    "linkerFlags": $(alicorn_json_string "$linker_flags")
  },
  "runtimeFiles": [$(alicorn_json_list '  ' "${ALICORN_CONFIG_RUNTIME[@]}")
  ],
  "licenses": [$(alicorn_json_list '  ' "${ALICORN_CONFIG_LICENSES[@]}")
  ],
  "dependencies": [$(alicorn_json_list '  ' "${dependencies[@]}")
  ],
  "wgpuNative": $wgpu_native_json
}
EOF
}
