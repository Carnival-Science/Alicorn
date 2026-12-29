alicorn_resolve_odin() {
	requested=${1-}
	source='--odin'
	if [ -z "$requested" ]; then
		requested=${ALICORN_ODIN:-}
		source='ALICORN_ODIN'
	fi
	if [ -z "$requested" ]; then
		requested=odin
		source='PATH'
	fi

	case "$requested" in
		*/*)
			resolved=$requested
			if [ ! -f "$resolved" ] || [ ! -x "$resolved" ]; then
				echo "Odin executable not found or not executable: $requested (from $source)" >&2
				return 127
			fi
			;;
		*)
			resolved=$(command -v "$requested" 2>/dev/null || true)
			if [ -z "$resolved" ] || [ ! -f "$resolved" ] || [ ! -x "$resolved" ]; then
				if [ "$source" = 'PATH' ]; then
					cat >&2 <<'EOF'
Odin was not found.

Install Odin: https://odin-lang.org/docs/install/
Then add the Odin directory to PATH, or set ALICORN_ODIN to the compiler executable.
EOF
				else
					echo "Odin executable '$requested' was not found (from $source)." >&2
				fi
				return 127
			fi
			;;
	esac

	case "$resolved" in
		/*) ;;
		*)
			resolved_dir=$(CDPATH='' cd -- "$(dirname -- "$resolved")" && pwd -P) || return 127
			resolved=$resolved_dir/$(basename -- "$resolved")
			;;
	esac

	# A compiler copied without its libraries, or a stale ODIN_ROOT, otherwise
	# surfaces as an internal compiler error.
	alicorn_odin_root=$( ("$resolved" root) 2>&1) || true
	alicorn_odin_root_problem=
	if [ -d "$alicorn_odin_root" ]; then
		for alicorn_odin_directory in base core vendor; do
			if [ ! -d "$alicorn_odin_root/$alicorn_odin_directory" ]; then
				alicorn_odin_root_problem="it has no $alicorn_odin_directory/ directory: $alicorn_odin_root"
				break
			fi
		done
	else
		case "$alicorn_odin_root" in
			*ODIN_ROOT*) alicorn_odin_root_problem=$(printf '%s\n' "$alicorn_odin_root" | grep ODIN_ROOT | head -n 1) ;;
		esac
	fi
	if [ -n "$alicorn_odin_root_problem" ]; then
		cat >&2 <<EOF
The Odin installation for $resolved is incomplete;
$alicorn_odin_root_problem

Keep odin together with its base/, core/ and vendor/ directories. If ODIN_ROOT is
set${ODIN_ROOT:+ (now $ODIN_ROOT)}, unset it or point it at that installation.
EOF
		return 127
	fi

	printf '%s\n' "$resolved"
}

# The Control Gallery is the only Alicorn package that imports AliKit. Its
# lock file is the one authoritative record of the AliKit revision; the
# bootstrap scripts and CI read it, and the default checkout is verified
# against it. The core runtime never needs AliKit.
alicorn_alikit_lock_field() {
	# $1 repo root, $2 field (repository|revision)
	sed -n "s/^[[:space:]]*\"$2\"[[:space:]]*:[[:space:]]*\"\([^\"]*\)\".*/\1/p" \
		"$1/examples/08_control_gallery/dependencies.lock.json" | head -n 1
}

alicorn_git_head_revision() {
	[ -e "$1/.git" ] || return 0
	command -v git >/dev/null 2>&1 || return 0
	git -C "$1" rev-parse --verify HEAD 2>/dev/null || true
}

# Prints the paths a git working tree has modified, staged, or added without
# tracking (ignored files excluded); prints nothing when it is clean or is not a
# git checkout.
alicorn_git_working_tree_changes() {
	[ -e "$1/.git" ] || return 0
	command -v git >/dev/null 2>&1 || return 0
	git -C "$1" status --porcelain=v1 --untracked-files=all 2>/dev/null | cut -c4- || true
}

alicorn_alikit_source_present() {
	[ -f "$1/progress/progress.odin" ] && [ -f "$1/dialog/dialog.odin" ]
}

# alicorn_resolve_alikit_root prints the AliKit source the gallery builds
# against.
#   * An explicit override (--alikit-root, or ALIKIT_ROOT) is used as given,
#     for developers changing both libraries. A revision that differs from the
#     lock is reported, not rejected.
#   * Otherwise the default checkout at .deps/alicorn-kit must exist and be at
#     the locked revision; tools/bootstrap_alikit.sh creates or updates it.
alicorn_resolve_alikit_root() {
	requested=${1-}
	repo_root=${2-}
	locked=$(alicorn_alikit_lock_field "$repo_root" revision)
	if [ -z "$locked" ]; then
		echo "AliKit lock examples/08_control_gallery/dependencies.lock.json must name a revision." >&2
		return 1
	fi
	override=$requested
	source='--alikit-root'
	if [ -z "$override" ] && [ -n "${ALIKIT_ROOT:-}" ]; then
		override=$ALIKIT_ROOT
		source='ALIKIT_ROOT'
	fi
	if [ -n "$override" ]; then
		case "$override" in
			/*) candidate=$override ;;
			*) candidate=$repo_root/$override ;;
		esac
		if ! alicorn_alikit_source_present "$candidate"; then
			echo "AliKit source was not found at '$override' (from $source). It must contain the progress and dialog packages." >&2
			return 1
		fi
		candidate=$(CDPATH='' cd -- "$candidate" && pwd -P) || return 1
		revision=$(alicorn_git_head_revision "$candidate")
		if [ "$revision" != "$locked" ]; then
			echo "warning: using AliKit override $candidate (from $source) at revision ${revision:-unknown (not a git checkout)}; the gallery lock pins $locked." >&2
		fi
		changes=$(alicorn_git_working_tree_changes "$candidate")
		if [ -n "$changes" ]; then
			echo "warning: AliKit override $candidate has $(printf '%s\n' "$changes" | wc -l | tr -d ' ') uncommitted change(s); building with them." >&2
		fi
		printf '%s\n' "$candidate"
		return 0
	fi

	candidate=$repo_root/.deps/alicorn-kit
	if ! alicorn_alikit_source_present "$candidate"; then
		cat >&2 <<'MSG'
AliKit source was not found. The Control Gallery imports AliKit's progress,
segmented, radio_group, notices, and dialog packages. Check out the locked
revision with:

    sh tools/bootstrap_alikit.sh

or, to build against your own AliKit checkout, pass --alikit-root PATH or set
ALIKIT_ROOT.
MSG
		return 1
	fi
	revision=$(alicorn_git_head_revision "$candidate")
	if [ "$revision" != "$locked" ]; then
		cat >&2 <<MSG
The AliKit checkout at .deps/alicorn-kit is at revision ${revision:-unknown (not a git checkout)}, but
examples/08_control_gallery/dependencies.lock.json pins $locked.
Run sh tools/bootstrap_alikit.sh to move it to the locked revision, or pass
--alikit-root PATH / set ALIKIT_ROOT to build against a different checkout.
MSG
		return 1
	fi
	changes=$(alicorn_git_working_tree_changes "$candidate")
	if [ -n "$changes" ]; then
		{
			echo "The AliKit checkout at .deps/alicorn-kit is at the locked revision but has"
			echo "uncommitted changes, so it is not the locked source:"
			printf '%s\n' "$changes" | head -n 5 | sed 's/^/    /'
			echo "Discard them (git -C .deps/alicorn-kit checkout -- . and git -C .deps/alicorn-kit"
			echo "clean -fd), or to build with them, pass --alikit-root .deps/alicorn-kit or set"
			echo "ALIKIT_ROOT."
		} >&2
		return 1
	fi
	candidate=$(CDPATH='' cd -- "$candidate" && pwd -P) || return 1
	printf '%s\n' "$candidate"
}

# AccessKit and static wgpu-native each ship a Rust runtime that defines
# rust_eh_personality. macOS ld64 rejects the duplicate symbol, so native
# consumers default to Odin's shared wgpu-native dylib. Linux's bfd linker
# rejects the same duplicate, so Linux defaults to Odin's shared wgpu-native
# library too. The absolute rpath keeps the shared wgpu-native resolvable
# without LD_LIBRARY_PATH.
alicorn_shared_wgpu_directory() {
	case "$(uname -s)" in
		Darwin)
			case "$(uname -m)" in
				arm64|aarch64) alicorn_wgpu_arch=aarch64 ;;
				x86_64) alicorn_wgpu_arch=x86_64 ;;
				*) echo "Unsupported macOS architecture: $(uname -m)" >&2; return 1 ;;
			esac
			alicorn_wgpu_relative="vendor/wgpu/lib/wgpu-macos-$alicorn_wgpu_arch-release/lib"
			;;
		Linux)
			case "$(uname -m)" in
				x86_64|amd64) alicorn_wgpu_arch=x86_64 ;;
				aarch64|arm64) alicorn_wgpu_arch=aarch64 ;;
				*) echo "Unsupported Linux architecture: $(uname -m)" >&2; return 1 ;;
			esac
			alicorn_wgpu_relative="vendor/wgpu/lib/wgpu-linux-$alicorn_wgpu_arch-release/lib"
			;;
		*) return 0 ;;
	esac
	# The compiler executable may be a Homebrew or Nix wrapper under bin/ while
	# the Odin distribution root (and its vendored library) lives elsewhere.
	# Ask Odin for its own root instead of deriving it from the executable path.
	alicorn_odin_root=$("$1" root) || return $?
	alicorn_odin_root=${alicorn_odin_root%/}
	printf '%s\n' "$alicorn_odin_root/$alicorn_wgpu_relative"
}

alicorn_shared_wgpu_flags() {
	alicorn_wgpu_lib_directory=$(alicorn_shared_wgpu_directory "$1") || return $?
	# Odin passes linker flags through a shell, so a path with a space is quoted.
	case "$alicorn_wgpu_lib_directory" in
		'') ;;
		*[[:space:]]*) printf '%s\n' "-Wl,-rpath,\"$alicorn_wgpu_lib_directory\"" ;;
		*) printf '%s\n' "-Wl,-rpath,$alicorn_wgpu_lib_directory" ;;
	esac
}

alicorn_macos_shared_wgpu_flags() {
	[ "$(uname -s)" = Darwin ] || return 0
	alicorn_shared_wgpu_flags "$1"
}

# The one place that decides which compiler arguments an Alicorn build needs.
# It calls CONSUMER with the Odin executable followed by the complete arguments,
# so that a build and tools/build.sh --print-config cannot disagree.
#
# Odin accepts -extra-linker-flags once. Any the application passes are merged
# with Alicorn's, the application's first so that its library paths win.
alicorn_with_odin_arguments() {
	alicorn_consumer=$1
	alicorn_odin_executable=$2
	alicorn_linker_flags=$3
	shift 3
	alicorn_own_linker_flags=
	alicorn_has_wgpu_shared=0
	alicorn_sdl_gpu=0
	alicorn_unread=$#
	while [ "$alicorn_unread" -gt 0 ]; do
		alicorn_argument=$1
		shift
		alicorn_unread=$((alicorn_unread - 1))
		case "$alicorn_argument" in
			-extra-linker-flags:*)
				alicorn_own_linker_flags="${alicorn_own_linker_flags:+$alicorn_own_linker_flags }${alicorn_argument#-extra-linker-flags:}"
				continue
				;;
			-define:WGPU_SHARED=*) alicorn_has_wgpu_shared=1 ;;
			-define:ALICORN_RENDERER=sdl_gpu|-define:ALICORN_RENDERER=sdl-gpu|-define:ALICORN_RENDERER=SDL_GPU) alicorn_sdl_gpu=1 ;;
		esac
		set -- "$@" "$alicorn_argument"
	done
	alicorn_os=$(uname -s)
	if [ "$alicorn_sdl_gpu" -eq 0 ] && { [ "$alicorn_os" = Linux ] || { [ "$alicorn_os" = Darwin ] && [ -z "${ALICORN_DARWIN_STATIC_WGPU:-}" ]; }; }; then
		if [ "$alicorn_has_wgpu_shared" -eq 0 ]; then
			set -- "$@" -define:WGPU_SHARED=true
		fi
		alicorn_wgpu_shared_flags=$(alicorn_shared_wgpu_flags "$alicorn_odin_executable") || return $?
		alicorn_linker_flags="$alicorn_linker_flags${alicorn_wgpu_shared_flags:+ $alicorn_wgpu_shared_flags}"
	fi
	if [ -z "${ALICORN_SKIP_SDL_LINK_FLAGS:-}" ]; then
		alicorn_linker_flags="$alicorn_linker_flags${ALICORN_SDL_LINK_FLAGS:+ $ALICORN_SDL_LINK_FLAGS}"
	fi
	alicorn_linker_flags="${alicorn_own_linker_flags:+$alicorn_own_linker_flags }$alicorn_linker_flags"
	alicorn_linker_flags=${alicorn_linker_flags# }
	alicorn_linker_flags=${alicorn_linker_flags% }
	if [ -n "${ALICORN_ACCESSKIT_BINDING_ROOT:-}" ]; then
		alicorn_binding_root=$ALICORN_ACCESSKIT_BINDING_ROOT
		[ -d "$alicorn_binding_root" ] || { echo "AccessKit binding collection does not exist: $alicorn_binding_root" >&2; return 1; }
	else
		alicorn_binding_root=$(alicorn_accesskit_binding_root) || return $?
	fi
	if [ -n "${ALICORN_ACCESSKIT_LIBRARY_DIRECTORY:-}" ]; then
		alicorn_c_library_directory=$ALICORN_ACCESSKIT_LIBRARY_DIRECTORY
		[ -d "$alicorn_c_library_directory" ] || { echo "AccessKit library collection does not exist: $alicorn_c_library_directory" >&2; return 1; }
	else
		alicorn_c_library_directory=$(alicorn_accesskit_library_directory) || return $?
	fi
	set -- "$@" "-collection:accesskit=$alicorn_binding_root" "-collection:accesskit_c=$alicorn_c_library_directory"
	[ -z "$alicorn_linker_flags" ] || set -- "$@" "-extra-linker-flags:$alicorn_linker_flags"
	"$alicorn_consumer" "$alicorn_odin_executable" "$@"
}

alicorn_run_odin() {
	"$@"
}

# Native callers need the standalone binding collection even when no native
# linker flags are required. Keep each compiler argument separate.
alicorn_odin_with_linker_flags() {
	alicorn_with_odin_arguments alicorn_run_odin "$@"
}

# Most callers are under tools/, where $0 is enough even in POSIX sh. A nested
# example build script has a different $0 directory, so prefer its established
# repository root when available.
if [ -n "${REPO_ROOT:-}" ]; then
	_alicorn_common_tools_dir=$REPO_ROOT/tools
else
	_alicorn_common_tools_dir=$(CDPATH='' cd -- "$(dirname -- "${BASH_SOURCE:-$0}")" && pwd -P)
fi
. "$_alicorn_common_tools_dir/accesskit.sh"
unset _alicorn_common_tools_dir
