#!/bin/sh

# Collect Linux native WebGPU evidence in one real desktop session. This is an
# automated evidence runner, not a substitute for the physical interaction and
# monitor-transition steps in docs/validation/hardware-validation-linux.md.
set -u

SCRIPT_DIR=$(CDPATH='' cd -- "$(dirname -- "$0")" && pwd -P)
REPO_ROOT=$(CDPATH='' cd -- "$SCRIPT_DIR/.." && pwd -P)
. "$SCRIPT_DIR/common.sh"

ODIN_ARG=
SESSION_ARG=
REPORT_DIR_ARG=

usage() {
	cat >&2 <<'EOF'
Usage: tools/validate_native_webgpu_linux.sh [options]

Options:
  --odin PATH          Odin executable (default: ALICORN_ODIN, then PATH)
  --session NAME       wayland or x11 (default: XDG_SESSION_TYPE)
  --report-dir PATH    Evidence directory (default: out/linux-webgpu-acceptance/<session>)
  --help               Show this help

Run once from a real Wayland session and once from a real X11 session. XWayland
inside a Wayland session does not count as the X11 pass. The runner rejects a
software Vulkan adapter and saves command logs plus summary.tsv.
EOF
}

while [ "$#" -gt 0 ]; do
	case "$1" in
		--odin)
			if [ "$#" -lt 2 ]; then usage; exit 2; fi
			ODIN_ARG=$2
			shift 2
			;;
		--session)
			if [ "$#" -lt 2 ]; then usage; exit 2; fi
			SESSION_ARG=$2
			shift 2
			;;
		--report-dir)
			if [ "$#" -lt 2 ]; then usage; exit 2; fi
			REPORT_DIR_ARG=$2
			shift 2
			;;
		--help|-h)
			usage
			exit 0
			;;
		*)
			echo "Unknown option: $1" >&2
			usage
			exit 2
			;;
	esac
done

if [ "$(uname -s)" != Linux ]; then
	echo 'This runner is Linux-only.' >&2
	exit 2
fi

SESSION=${SESSION_ARG:-${XDG_SESSION_TYPE:-}}
case "$SESSION" in
	wayland)
		if [ "${XDG_SESSION_TYPE:-}" != wayland ] || [ -z "${WAYLAND_DISPLAY:-}" ] || [ -z "${XDG_RUNTIME_DIR:-}" ]; then
			echo 'A real Wayland login session with WAYLAND_DISPLAY and XDG_RUNTIME_DIR is required.' >&2
		exit 2
		fi
		SDL_VIDEO_DRIVER=wayland
		;;
	x11)
		if [ "${XDG_SESSION_TYPE:-}" != x11 ] || [ -z "${DISPLAY:-}" ]; then
			echo 'A real X11 login session with DISPLAY is required; XWayland is not the X11 pass.' >&2
			exit 2
		fi
		SDL_VIDEO_DRIVER=x11
		;;
	*)
		echo "Select --session wayland or --session x11 (current XDG_SESSION_TYPE='${XDG_SESSION_TYPE:-unset}')." >&2
		exit 2
		;;
esac
export SDL_VIDEO_DRIVER

ODIN=$(alicorn_resolve_odin "$ODIN_ARG") || exit $?
if [ -n "$REPORT_DIR_ARG" ]; then
	REPORT_DIR=$REPORT_DIR_ARG
else
	REPORT_DIR="out/linux-webgpu-acceptance/$SESSION"
fi
case "$REPORT_DIR" in
	/*) ;;
	*) REPORT_DIR="$REPO_ROOT/$REPORT_DIR" ;;
esac
mkdir -p "$REPORT_DIR/logs"
REPORT_DIR=$(CDPATH='' cd -- "$REPORT_DIR" && pwd -P)
LOG_DIR="$REPORT_DIR/logs"
SUMMARY="$REPORT_DIR/summary.tsv"
COMMANDS="$REPORT_DIR/commands.txt"

printf 'gate\tstatus\tlog\n' > "$SUMMARY"
: > "$COMMANDS"
failed=0

record_status() {
	printf '%s\t%s\t%s\n' "$1" "$2" "$3" >> "$SUMMARY"
}

record_command() {
	name=$1
	shift
	{
		printf '%s:' "$name"
		for argument in "$@"; do printf ' %s' "$argument"; done
		printf '\n'
	} >> "$COMMANDS"
}

run_required() {
	name=$1
	shift
	log="$LOG_DIR/$name.log"
	record_command "$name" "$@"
	if "$@" > "$log" 2>&1; then
		record_status "$name" PASS "$log"
		printf 'PASS %s\n' "$name"
		return 0
	fi
	record_status "$name" FAIL "$log"
	printf 'FAIL %s (see %s)\n' "$name" "$log" >&2
	cat "$log" >&2
	failed=1
	return 1
}

check_log() {
	name=$1
	log=$2
	pattern=$3
	if grep -E -i -q "$pattern" "$log"; then
		record_status "$name" PASS "$log"
		printf 'PASS %s\n' "$name"
		return 0
	fi
	record_status "$name" FAIL "$log"
	printf 'FAIL %s (pattern not found: %s; see %s)\n' "$name" "$pattern" "$log" >&2
	failed=1
	return 1
}

reject_log() {
	name=$1
	log=$2
	pattern=$3
	if grep -E -i -q "$pattern" "$log"; then
		record_status "$name" FAIL "$log"
		printf 'FAIL %s (unexpected pattern: %s; see %s)\n' "$name" "$pattern" "$log" >&2
		failed=1
		return 1
	fi
	record_status "$name" PASS "$log"
	printf 'PASS %s\n' "$name"
	return 0
}

check_physical_vulkan_adapter() {
	name=$1
	log=$2
	adapter=$(grep -E -i '\[alicorn-webgpu\] adapter backend=Vulkan ' "$log" | head -n 1 || true)
	if [ -z "$adapter" ]; then
		record_status "$name" FAIL "$log"
		printf 'FAIL %s (no Vulkan adapter block; see %s)\n' "$name" "$log" >&2
		failed=1
		return 1
	fi
	lower=$(printf '%s' "$adapter" | tr '[:upper:]' '[:lower:]')
	case "$lower" in
		*type=discretegpu*|*type=integratedgpu*) ;;
		*)
			record_status "$name" FAIL "$log"
			printf 'FAIL %s (adapter is not classified as a physical GPU): %s\n' "$name" "$adapter" >&2
			failed=1
			return 1
			;;
	esac
	case "$lower" in
		*llvmpipe*|*lavapipe*|*swiftshader*|*software*)
			record_status "$name" FAIL "$log"
			printf 'FAIL %s (software Vulkan adapter): %s\n' "$name" "$adapter" >&2
			failed=1
			return 1
			;;
	esac
	record_status "$name" PASS "$log"
	printf 'PASS %s: %s\n' "$name" "$adapter"
	return 0
}

{
	printf 'git_revision=%s\n' "$(git -C "$REPO_ROOT" rev-parse HEAD)"
	printf 'git_status='; git -C "$REPO_ROOT" status --short
	printf 'odin_path=%s\n' "$ODIN"
	printf 'odin_version='; "$ODIN" version 2>&1 || true
	printf 'session=%s\n' "$SESSION"
	printf 'kernel='; uname -srvm
	for variable in XDG_SESSION_TYPE WAYLAND_DISPLAY DISPLAY XDG_RUNTIME_DIR XDG_CURRENT_DESKTOP DESKTOP_SESSION SDL_VIDEO_DRIVER; do
		value=$(printenv "$variable" 2>/dev/null || true)
		printf '%s=%s\n' "$variable" "$value"
	done
	if command -v vulkaninfo >/dev/null 2>&1; then
		printf '\n[vulkaninfo --summary]\n'
		vulkaninfo --summary 2>&1 || true
	else
		printf '\nvulkaninfo=unavailable\n'
	fi
} > "$REPORT_DIR/environment.txt"

cd "$REPO_ROOT"
if ! run_required build-webgpu-feasibility sh "$REPO_ROOT/examples/15_webgpu_feasibility/build.sh" --odin "$ODIN" --native-only; then
	echo "WebGPU acceptance stopped after the feasibility fixture build failed. Evidence: $REPORT_DIR" >&2
	exit 1
fi

case "$(uname -m)" in
    x86_64) arch=x86_64 ;;
    aarch64|arm64) arch=aarch64 ;;
    *) echo "Unsupported Linux architecture" >&2; exit 1 ;;
esac
odin_root=$("$ODIN" root)
wgpu_dir="$odin_root/vendor/wgpu/lib/wgpu-linux-$arch-release/lib"
link_flags="-Wl,-rpath,$wgpu_dir"
mkdir -p "$REPO_ROOT/out/linux-validation"
if ! run_required build-native-ui alicorn_odin_with_linker_flags "$ODIN" "$link_flags" \
	build examples/16_native_webgpu_ui "-collection:alicorn=$REPO_ROOT" \
	-define:WGPU_SHARED=true -out:out/linux-validation/native_webgpu_ui; then
	echo "WebGPU acceptance stopped after the native UI build failed. Evidence: $REPORT_DIR" >&2
	exit 1
fi

FEASIBILITY="$REPO_ROOT/examples/15_webgpu_feasibility/out/webgpu_feasibility_smoke"
FEASIBILITY_RESIZE="$REPO_ROOT/examples/15_webgpu_feasibility/out/webgpu_feasibility_resize_smoke"
NATIVE_UI="$REPO_ROOT/out/linux-validation/native_webgpu_ui"
if ! run_required feasibility-readback "$FEASIBILITY" --backend=vulkan; then
	echo "WebGPU acceptance stopped after readback failed. Evidence: $REPORT_DIR" >&2
	exit 1
fi
FEASIBILITY_LOG="$LOG_DIR/feasibility-readback.log"
check_log feasibility-adapter "$FEASIBILITY_LOG" 'adapter info backend=Vulkan type=(DiscreteGPU|IntegratedGPU)' || true
check_log readback-core "$FEASIBILITY_LOG" 'async RGBA8 readback core PASS' || true
check_log readback-compositor "$FEASIBILITY_LOG" 'async RGBA8 readback compositor PASS' || true
check_log readback-effects "$FEASIBILITY_LOG" 'async RGBA8 readback effects PASS' || true
check_log readback-accessibility-material "$FEASIBILITY_LOG" 'rounded accessibility-material readback PASS' || true
check_log readback-retained-effects "$FEASIBILITY_LOG" 'retained issue248 effect readback PASS' || true
reject_log readback-diagnostics "$FEASIBILITY_LOG" 'uncaptured (device|WebGPU) error|Validation Error|readback .* FAIL' || true
if grep -E -i -q 'vendor=llvmpipe|device=llvmpipe|description=.*(lavapipe|swiftshader)' "$FEASIBILITY_LOG"; then
	record_status feasibility-software-adapter FAIL "$FEASIBILITY_LOG"
	printf 'FAIL feasibility-software-adapter (software Vulkan adapter; see %s)\n' "$FEASIBILITY_LOG" >&2
	failed=1
else
	record_status feasibility-software-adapter PASS "$FEASIBILITY_LOG"
fi

if ! run_required feasibility-resize "$FEASIBILITY_RESIZE" --backend=vulkan; then
	echo "WebGPU acceptance stopped after resize readback failed. Evidence: $REPORT_DIR" >&2
	exit 1
fi
RESIZE_LOG="$LOG_DIR/feasibility-resize.log"
check_log resize-adapter "$RESIZE_LOG" "adapter info backend=Vulkan type=(DiscreteGPU|IntegratedGPU)" || true
reject_log resize-software-adapter "$RESIZE_LOG" "adapter info .*(llvmpipe|lavapipe|swiftshader)" || true
check_log resize-during-animation "$RESIZE_LOG" 'during-animation SurfacePresent submitted at 800x450' || true
check_log resize-after-animation "$RESIZE_LOG" 'post-animation SurfacePresent submitted at 720x405' || true

if ! run_required native-ui-smoke "$NATIVE_UI" --smoke --timings --backend=vulkan; then
	echo "WebGPU acceptance stopped after native UI smoke failed. Evidence: $REPORT_DIR" >&2
	exit 1
fi
UI_LOG="$LOG_DIR/native-ui-smoke.log"
check_physical_vulkan_adapter ui-smoke-adapter "$UI_LOG" || true
check_log ui-smoke-presented-frame "$UI_LOG" 'frames_presented=[1-9][0-9]*' || true
reject_log ui-smoke-diagnostics "$UI_LOG" 'uncaptured (device|WebGPU) error|Validation Error|presentation failed' || true

if ! run_required secondary-window-smoke "$NATIVE_UI" --child-smoke --timings --backend=vulkan; then
	echo "WebGPU acceptance stopped after secondary-window smoke failed. Evidence: $REPORT_DIR" >&2
	exit 1
fi
CHILD_LOG="$LOG_DIR/secondary-window-smoke.log"
check_physical_vulkan_adapter secondary-window-adapter "$CHILD_LOG" || true
check_log secondary-window-presented-frame "$CHILD_LOG" 'secondary window presented' || true
reject_log secondary-window-diagnostics "$CHILD_LOG" 'uncaptured (device|WebGPU) error|Validation Error|presentation failed' || true

if ! run_required synthetic-loss-recovery "$NATIVE_UI" --smoke --test-simulate-unexpected-device-loss --timings --backend=vulkan; then
	echo "WebGPU acceptance stopped after synthetic recovery failed. Evidence: $REPORT_DIR" >&2
	exit 1
fi
LOSS_LOG="$LOG_DIR/synthetic-loss-recovery.log"
check_physical_vulkan_adapter recovery-adapter "$LOSS_LOG" || true
check_log synthetic-loss-injected "$LOSS_LOG" 'test injection: simulating an unexpected Unknown device-loss callback' || true
check_log synthetic-loss-recovered "$LOSS_LOG" 'WebGPU device recovered; retained application state preserved' || true
reject_log synthetic-loss-diagnostics "$LOSS_LOG" 'uncaptured (device|WebGPU) error|Validation Error|device recovery failed|device lost without recovery' || true

printf '\nEvidence directory: %s\n' "$REPORT_DIR"
printf 'Summary: %s\n' "$SUMMARY"
if [ "$failed" -ne 0 ]; then
	printf 'Automated Linux native WebGPU validation: FAIL\n' >&2
	exit 1
fi
printf 'Automated Linux native WebGPU validation: PASS (session=%s)\n' "$SESSION"
