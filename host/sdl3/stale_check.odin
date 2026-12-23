#+build !js

package sdl3_host

import alicorn "alicorn:runtime"
import host_stale_check "alicorn:host/stale_check"
import "vendor:sdl3"

// sdl3_webgpu_stale_check_before_wait checks one window just before the host
// loop blocks. redraw means the check left work to present first. See
// host/stale_check for what it does and how often.
@(private)
sdl3_webgpu_stale_check_before_wait :: proc(
	state: ^host_stale_check.State,
	window: ^host_stale_check.Window,
	application: ^SDL3_WebGPU_Application,
	now_ns: u64,
) -> (remaining_ns: u64, redraw: bool) {
	if application == nil || !application.initialized || application.step_in_progress { return }
	rt, status := alicorn.hosted_runtime_borrow(&application.hosted)
	if status != .Ok { return }
	// A description that pumps window messages must not start a nested step.
	application.step_in_progress = true
	defer application.step_in_progress = false
	semantics := alicorn.semantic_revision(rt)
	ran: bool
	remaining_ns, ran = host_stale_check.before_wait(state, window, rt, now_ns, proc(data: rawptr, _: ^alicorn.Runtime) {
		application := cast(^SDL3_WebGPU_Application)data
		_ = alicorn.hosted_runtime_describe_once(&application.hosted, u64(sdl3.GetTicksNS()))
	}, rawptr(application))
	// Only a check that ran may keep the host awake: a hidden window can hold a
	// pending frame for as long as it stays hidden.
	// An accessibility-only repair draws nothing, but the next step has to send it.
	redraw = ran && (alicorn.semantic_revision(rt) != semantics || rt.invalidated || alicorn.presentation_needs_frame(rt) || alicorn.frame_needs_submission(rt))
	return
}
