package sdl3_host

import "core:fmt"
import diag "alicorn:host/diagnostics"

sdl3_diagnostics_start_slow_export :: proc(diagnostics: ^SDL3_Diagnostics) {
	root := diagnostics.options.slow_frame_dir
	owned := false
	if root == "" { root = diagnostics.options.capture_dir }
	if root == "" {
		root, _ = sdl3_diagnostics_default_capture_dir()
		owned = true
	}
	defer if owned { delete(root) }
	if !diag.slow_export_start(&diagnostics.slow_export, root, diagnostics.slow_capture,
		&diagnostics.recorder, diag.calibrate_clock(sdl3_diagnostics_monotonic_now)) {
		fmt.eprintln("[alicorn-slow-capture] could not start export")
	}
}

sdl3_diagnostics_stop_slow_export :: proc(diagnostics: ^SDL3_Diagnostics) {
	if diagnostics.slow_capture.triggered && !diagnostics.slow_capture.ready {
		diagnostics.slow_capture.ready = true
		sdl3_diagnostics_start_slow_export(diagnostics)
	}
	diag.slow_export_stop(&diagnostics.slow_export)
}
