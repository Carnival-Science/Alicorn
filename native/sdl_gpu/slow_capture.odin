package alicorn_sdl_gpu

import "core:fmt"
import diag "alicorn:host/diagnostics"
import "vendor:sdl3"

Native_Slow_Capture :: struct {
	state: diag.Slow_Capture,
	export: diag.Slow_Export,
}

native_diagnostics_clock_now :: proc() -> u64 { return u64(sdl3.GetTicksNS()) }

native_slow_export_start :: proc(slow: ^Native_Slow_Capture, options: ^Native_Diagnostics_Options, recorder: ^Native_Flight_Recorder) {
	root := options.slow_frame_dir
	owned := false
	if root == "" { root = options.capture_dir }
	if root == "" {
		root, _ = native_diagnostics_default_capture_dir()
		owned = true
	}
	defer if owned { delete(root) }
	if !diag.slow_export_start(&slow.export, root, slow.state, recorder, diag.calibrate_clock(native_diagnostics_clock_now)) {
		fmt.eprintln("[alicorn-slow-capture] could not start export")
	}
}

native_slow_capture_stop :: proc(slow: ^Native_Slow_Capture, options: ^Native_Diagnostics_Options, recorder: ^Native_Flight_Recorder) {
	if slow.state.triggered && !slow.state.ready {
		slow.state.ready = true
		native_slow_export_start(slow, options, recorder)
	}
	diag.slow_export_stop(&slow.export)
}
