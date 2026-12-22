package alicorn_sdl_gpu

import alicorn "../../runtime"
import host_stale_check "alicorn:host/stale_check"

// The main window's use of the shared stale description check. See
// host/stale_check for what it does and how often.
@(private)
Native_Stale_Describe :: struct {
	application: ^Application,
	metrics: ^Window_Metrics,
}

native_stale_check_before_wait :: proc(
	state: ^host_stale_check.State,
	window: ^host_stale_check.Window,
	application: ^Application,
	rt: ^alicorn.Runtime,
	metrics: ^Window_Metrics,
	now_ns: u64,
) -> (remaining_ns: u64, ran: bool) {
	if application == nil || application.build == nil || metrics == nil { return }
	describe := Native_Stale_Describe{application, metrics}
	return host_stale_check.before_wait(state, window, rt, now_ns, proc(data: rawptr, rt: ^alicorn.Runtime) {
		describe := cast(^Native_Stale_Describe)data
		_ = native_motion_clock_set_current_time(rt)
		_ = describe.application.build(describe.application.state, rt,
			describe.metrics.logical_width, describe.metrics.logical_height, describe.metrics.display_scale)
	}, rawptr(&describe))
}
