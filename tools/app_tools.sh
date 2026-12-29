#!/usr/bin/env bash
# Shared preparation for the public package-oriented entry points.

set -eo pipefail

ALICORN_APP_TOOLS_DIR=$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")" && pwd -P)
ALICORN_APP_ROOT=$(cd -- "$ALICORN_APP_TOOLS_DIR/.." && pwd -P)
REPO_ROOT=$ALICORN_APP_ROOT
export REPO_ROOT
# WebGPU is the default native renderer. The explicit SDL_GPU development
# override is selected with --renderer=sdl-gpu (or -define:ALICORN_RENDERER=sdl_gpu)
# and does not acquire a wgpu-native runtime.
if [ "${ALICORN_APP_WEBGPU:-1}" = 1 ]; then
	unset ALICORN_DARWIN_STATIC_WGPU
else
	ALICORN_DARWIN_STATIC_WGPU=1
	export ALICORN_DARWIN_STATIC_WGPU
fi
. "$ALICORN_APP_TOOLS_DIR/common.sh"

alicorn_app_usage() {
	cat >&2 <<'EOF'
Usage: tools/{build,run,test,check}.sh TARGET [options] [ODIN-ARG ...] [-- APP-ARG ...]

TARGET is a package directory or an Odin source file. A source file selects
its containing package unless --file requests Odin's single-file mode.
Options: --odin PATH, --output FILE (build/run), --release, --file,
         --webgpu, --renderer=webgpu|sdl-gpu, --sdl-gpu, --alikit-root PATH.
Odin arguments are forwarded as written.
Only run.sh accepts application arguments after --.
build.sh --print-config [options] prints what a build needs as JSON and does not
build. See docs/build-contract.md.
EOF
}

alicorn_app_parse_args() {
	if [ "$#" -eq 1 ] && { [ "$1" = '--help' ] || [ "$1" = '-h' ]; }; then
		alicorn_app_usage
		exit 0
	fi
	[ "$#" -ge 1 ] || { alicorn_app_usage; return 2; }
	ALICORN_APP_TARGET_INPUT=$1
	shift
	ALICORN_APP_ODIN_ARG=
	ALICORN_APP_OUTPUT_ARG=
	ALICORN_APP_FILE_MODE=0
	ALICORN_APP_RELEASE=0
	ALICORN_APP_WEBGPU=${ALICORN_APP_WEBGPU:-1}
	ALICORN_APP_RENDERER=${ALICORN_APP_RENDERER:-webgpu}
	ALICORN_APP_ALIKIT_ARG=
	ALICORN_APP_ODIN_ARGS=()
	ALICORN_APP_ARGS=()
	local renderer_value=
	while [ "$#" -gt 0 ]; do
		case "$1" in
			--help|-h) alicorn_app_usage; exit 0 ;;
			--odin)
				[ "$#" -ge 2 ] || { echo 'Expected a path after --odin.' >&2; return 2; }
				ALICORN_APP_ODIN_ARG=$2; shift 2 ;;
			--output)
				[ "$#" -ge 2 ] || { echo 'Expected a path after --output.' >&2; return 2; }
				ALICORN_APP_OUTPUT_ARG=$2; shift 2 ;;
			--alikit-root)
				[ "$#" -ge 2 ] || { echo 'Expected a path after --alikit-root.' >&2; return 2; }
				ALICORN_APP_ALIKIT_ARG=$2; shift 2 ;;
			--file) ALICORN_APP_FILE_MODE=1; shift ;;
			--release) ALICORN_APP_RELEASE=1; shift ;;
			--webgpu) ALICORN_APP_RENDERER=webgpu; shift ;;
			--sdl-gpu) ALICORN_APP_RENDERER=sdl_gpu; shift ;;
			--renderer)
				[ "$#" -ge 2 ] || { echo 'Expected webgpu or sdl-gpu after --renderer.' >&2; return 2; }
				renderer_value=$2; shift 2 ;;
			--renderer=*) renderer_value=${1#--renderer=}; shift ;;
			--) shift; ALICORN_APP_ARGS=("$@"); break ;;
			*) ALICORN_APP_ODIN_ARGS+=("$1"); shift ;;
		esac
		case "$renderer_value" in
			'') ;;
			webgpu|web-gpu|gpu) ALICORN_APP_RENDERER=webgpu; renderer_value= ;;
			sdl-gpu|sdl_gpu|sdlgpu|native) ALICORN_APP_RENDERER=sdl_gpu; renderer_value= ;;
			*) echo "Unknown renderer '$renderer_value'; use webgpu or sdl-gpu." >&2; return 2 ;;
		esac
	done
	local wgpu_shared_override= argument has_renderer_define=0
	for argument in "${ALICORN_APP_ODIN_ARGS[@]}"; do
		case "$argument" in
			-define:WGPU_SHARED=true) wgpu_shared_override=true ;;
			-define:WGPU_SHARED=false) wgpu_shared_override=false ;;
			-define:ALICORN_RENDERER=sdl_gpu|-define:ALICORN_RENDERER=sdl-gpu|-define:ALICORN_RENDERER=SDL_GPU) ALICORN_APP_RENDERER=sdl_gpu; has_renderer_define=1 ;;
			-define:ALICORN_RENDERER=webgpu|-define:ALICORN_RENDERER=WebGPU) ALICORN_APP_RENDERER=webgpu; has_renderer_define=1 ;;
		esac
	done
	if [ "$ALICORN_APP_RENDERER" = sdl_gpu ]; then
		if [ "$has_renderer_define" = 0 ]; then
			ALICORN_APP_ODIN_ARGS+=(-define:ALICORN_RENDERER=sdl_gpu)
		fi
		ALICORN_APP_WEBGPU=0
		ALICORN_DARWIN_STATIC_WGPU=1
		export ALICORN_DARWIN_STATIC_WGPU
	else
		if [ -z "$wgpu_shared_override" ]; then
			ALICORN_APP_ODIN_ARGS+=(-define:WGPU_SHARED=true)
			wgpu_shared_override=true
		fi
		if [ "$wgpu_shared_override" = true ]; then
			ALICORN_APP_WEBGPU=1
			unset ALICORN_DARWIN_STATIC_WGPU
		else
			ALICORN_APP_WEBGPU=0
			ALICORN_DARWIN_STATIC_WGPU=1
			export ALICORN_DARWIN_STATIC_WGPU
		fi
	fi
}

alicorn_app_resolve_target() {
	local input=$ALICORN_APP_TARGET_INPUT parent base
	if [ -f "$input" ]; then
		parent=$(CDPATH='' cd -- "$(dirname -- "$input")" && pwd -P) || return 1
		base=$(basename -- "$input")
		case "$base" in *.odin) ;; *) echo "Expected an Odin source file: $input" >&2; return 2 ;; esac
		ALICORN_APP_SOURCE_FILE=$parent/$base
		ALICORN_APP_PACKAGE_ROOT=$parent
		if [ "$ALICORN_APP_FILE_MODE" -eq 1 ]; then
			ALICORN_APP_ODIN_TARGET=("$ALICORN_APP_SOURCE_FILE" -file)
			ALICORN_APP_NAME=${base%.odin}
		else
			ALICORN_APP_ODIN_TARGET=("$ALICORN_APP_PACKAGE_ROOT")
			ALICORN_APP_NAME=$(basename -- "$parent")
		fi
	elif [ -d "$input" ]; then
		[ "$ALICORN_APP_FILE_MODE" -eq 0 ] || { echo '--file requires an Odin source file target.' >&2; return 2; }
		ALICORN_APP_PACKAGE_ROOT=$(CDPATH='' cd -- "$input" && pwd -P) || return 1
		ALICORN_APP_SOURCE_FILE=
		ALICORN_APP_ODIN_TARGET=("$ALICORN_APP_PACKAGE_ROOT")
		ALICORN_APP_NAME=$(basename -- "$ALICORN_APP_PACKAGE_ROOT")
	else
		echo "Package or Odin source file not found: $input" >&2
		return 1
	fi

	if [ -n "$ALICORN_APP_OUTPUT_ARG" ]; then
		case "$ALICORN_APP_OUTPUT_ARG" in
			/*) ALICORN_APP_OUTPUT=$ALICORN_APP_OUTPUT_ARG ;;
			*) ALICORN_APP_OUTPUT=$PWD/$ALICORN_APP_OUTPUT_ARG ;;
		esac
	else
		case "$ALICORN_APP_PACKAGE_ROOT" in
			"$ALICORN_APP_ROOT"|"$ALICORN_APP_ROOT"/*)
				local relative
				if [ "$ALICORN_APP_PACKAGE_ROOT" = "$ALICORN_APP_ROOT" ]; then relative=.; else relative=${ALICORN_APP_PACKAGE_ROOT#"$ALICORN_APP_ROOT"/}; fi
				ALICORN_APP_OUTPUT=$ALICORN_APP_ROOT/out/apps/$relative/$ALICORN_APP_NAME ;;
			*) ALICORN_APP_OUTPUT=$ALICORN_APP_PACKAGE_ROOT/build/$ALICORN_APP_NAME ;;
		esac
	fi
	case "$ALICORN_APP_OUTPUT" in
		*.exe) ALICORN_APP_TEST_OUTPUT=${ALICORN_APP_OUTPUT%.exe}-tests.exe ;;
		*) ALICORN_APP_TEST_OUTPUT=$ALICORN_APP_OUTPUT-tests ;;
	esac
	case "$(uname -s)" in MINGW*|MSYS*|CYGWIN*) ALICORN_APP_OUTPUT=${ALICORN_APP_OUTPUT%.exe}.exe ;; esac
}

alicorn_app_require_sdl() {
	case "$(uname -s)" in
		Darwin)
			if ! command -v pkg-config >/dev/null 2>&1 || ! pkg-config --atleast-version=3.4.20 sdl3 >/dev/null 2>&1; then
				cat >&2 <<'EOF'
SDL3 3.4.20 or newer was not found through pkg-config.
Install or upgrade it with `brew install sdl3`, then retry the build.
EOF
				return 1
			fi
			;;
		Linux)
			if ! command -v pkg-config >/dev/null 2>&1 || ! pkg-config --exists sdl3; then
				cat >&2 <<'EOF'
SDL3 development files were not found through pkg-config.
Install the SDL3 development package for your distribution (for example,
`sudo apt install libsdl3-dev pkg-config`) and retry the build.
EOF
				return 1
			fi
			;;
	esac
}

alicorn_app_prepare() {
	ALICORN_APP_ODIN=$(alicorn_resolve_odin "$ALICORN_APP_ODIN_ARG") || return $?
	if ! ALICORN_APP_LINK_FLAGS=$(alicorn_accesskit_linker_flags); then
		cat >&2 <<'EOF'
Could not prepare Alicorn's pinned AccessKit dependency. Check network access to
GitHub, or restore the matching .deps/odin-accesskit and .deps/accesskit cache
(or their counterparts in ALICORN_CACHE_DIR when it is set).
See docs/consumer.md for the dependency and offline-build contract.
EOF
		return 1
	fi
	ALICORN_APP_COLLECTION_ARGS=("-collection:alicorn=$ALICORN_APP_ROOT")
	if [ -n "$ALICORN_APP_ALIKIT_ARG" ] || [ -n "${ALIKIT_ROOT:-}" ] ||
	   [ "$ALICORN_APP_PACKAGE_ROOT" = "$ALICORN_APP_ROOT/examples/08_control_gallery" ]; then
		local alikit
		alikit=$(alicorn_resolve_alikit_root "$ALICORN_APP_ALIKIT_ARG" "$ALICORN_APP_ROOT") || return $?
		ALICORN_APP_COLLECTION_ARGS+=("-collection:alikit=$alikit")
	fi
	if [ "$ALICORN_APP_RELEASE" -eq 1 ]; then
		local has_optimization_argument=0 argument
		for argument in "${ALICORN_APP_ODIN_ARGS[@]}"; do
			case "$argument" in -o:*) has_optimization_argument=1; break ;; esac
		done
		if [ "$has_optimization_argument" -eq 0 ]; then
			ALICORN_APP_ODIN_ARGS+=(-o:speed)
		fi
	fi
}

# Prints the build contract instead of building. Odin's arguments come from the
# same procedure as alicorn_app_build's, without the package and -out.
alicorn_app_print_config() {
	case "$(uname -s)" in
		Darwin|Linux) ;;
		*) echo 'Use tools/build.ps1 -PrintConfig on Windows.' >&2; return 2 ;;
	esac
	. "$ALICORN_APP_TOOLS_DIR/build_config.sh"
	alicorn_with_odin_arguments alicorn_print_config "$ALICORN_APP_ODIN" "$ALICORN_APP_LINK_FLAGS" \
		"${ALICORN_APP_COLLECTION_ARGS[@]}" "${ALICORN_APP_ODIN_ARGS[@]}"
}

alicorn_app_build() {
	local output=$1
	shift
	mkdir -p "$(dirname -- "$output")"
	alicorn_odin_with_linker_flags "$ALICORN_APP_ODIN" "$ALICORN_APP_LINK_FLAGS" \
		build "${ALICORN_APP_ODIN_TARGET[@]}" "${ALICORN_APP_COLLECTION_ARGS[@]}" \
		"-out:$output" "$@"
}

alicorn_app_stage_sdl() {
	case "$(uname -s)" in
		MINGW*|MSYS*|CYGWIN*)
			local odin_root sdl
			odin_root=$("$ALICORN_APP_ODIN" root) || return $?
			sdl=$odin_root/vendor/sdl3/SDL3.dll
			[ -s "$sdl" ] || { echo "SDL3.dll not found at '$sdl'. Use an Odin distribution with vendor/sdl3." >&2; return 1; }
			[ "$(wc -c < "$sdl")" -gt 100000 ] || { echo "SDL3.dll at '$sdl' appears to be a Git LFS pointer; run git lfs pull in the Odin checkout." >&2; return 1; }
			mkdir -p "$1"
			cp -f "$sdl" "$1/SDL3.dll"
			if [ "$ALICORN_APP_WEBGPU" = 1 ]; then
				local wgpu expected actual
				wgpu=$odin_root/vendor/wgpu/lib/wgpu-windows-x86_64-msvc-release/lib/wgpu_native.dll
				[ -s "$wgpu" ] || { echo "Shared wgpu-native DLL not found at '$wgpu'. Install Odin's pinned WebGPU runtime used by PR #282." >&2; return 1; }
				[ "$(wc -c < "$wgpu")" -gt 100000 ] || { echo "wgpu_native.dll at '$wgpu' appears incomplete." >&2; return 1; }
				expected=5e26249c40dcdac43f5adca3195fcf40e4ec6c67472b38510165f411fcc198e7
				if command -v sha256sum >/dev/null 2>&1; then
					actual=$(sha256sum "$wgpu" | awk '{print $1}')
				elif command -v shasum >/dev/null 2>&1; then
					actual=$(shasum -a 256 "$wgpu" | awk '{print $1}')
				else
					echo 'A SHA-256 utility is required to stage the pinned wgpu-native runtime.' >&2
					return 1
				fi
				[ "$actual" = "$expected" ] || { echo "wgpu_native.dll does not match Odin's pinned v29.0.1.1 artifact ($actual)." >&2; return 1; }
				cp -f "$wgpu" "$1/wgpu_native.dll"
			fi
			;;
	esac
}

alicorn_app_check() {
	alicorn_app_prepare
	local accesskit accesskit_c
	accesskit=$(alicorn_accesskit_binding_root) || return $?
	accesskit_c=$(alicorn_accesskit_library_directory) || return $?
	"$ALICORN_APP_ODIN" check "${ALICORN_APP_ODIN_TARGET[@]}" \
		"${ALICORN_APP_COLLECTION_ARGS[@]}" "-collection:accesskit=$accesskit" \
		"-collection:accesskit_c=$accesskit_c" -no-entry-point "${ALICORN_APP_ODIN_ARGS[@]}"
}

alicorn_app_test() {
	alicorn_app_prepare
	mkdir -p "$(dirname -- "$ALICORN_APP_TEST_OUTPUT")"
	alicorn_app_stage_sdl "$(dirname -- "$ALICORN_APP_TEST_OUTPUT")"
	alicorn_odin_with_linker_flags "$ALICORN_APP_ODIN" "$ALICORN_APP_LINK_FLAGS" \
		test "${ALICORN_APP_ODIN_TARGET[@]}" "${ALICORN_APP_COLLECTION_ARGS[@]}" \
		"-out:$ALICORN_APP_TEST_OUTPUT" "${ALICORN_APP_ODIN_ARGS[@]}"
}
