#+build !js

package alicorn

import "core:fmt"
import "core:testing"

Wake_Loop_App :: struct {
	shown, wakes: int,
	// streaming makes every wake carry a result the screen shows.
	streaming: bool,
}

// wake_loop_run takes count wake turns, one description each, gap_ns apart on
// the diagnostic's clock. It observes with that clock itself, so it runs the
// callback and policy without application_wake_deliver.
@(private="file")
wake_loop_run :: proc(host: ^Hosted_Runtime, count: int, gap_ns: u64) {
	state, _ := hosted_runtime_get_state(host)
	now := state.runtime.wake_loop.last_wake_ns
	for _ in 0..<count {
		now += gap_ns
		wake_loop_observe(&state.runtime, now)
		state.on_wake(state.app_state, &state.runtime)
		_ = application_wake_settle(&state.runtime, state.wake_update_policy)
		_ = hosted_runtime_step(host, 1)
		_ = hosted_runtime_frame_submission_succeeded(host)
	}
}

@(private="file")
wake_loop_open :: proc(host: ^Hosted_Runtime, app: ^Wake_Loop_App) -> bool {
	if hosted_runtime_init(host, Hosted_Runtime_Config{
		state=rawptr(app), logical_width=240, logical_height=120,
		pixel_width=240, pixel_height=120, dpi_scale=1,
		render=proc(data: rawptr, ui: ^UI, width, height: int, dpi: f32) {
			app := (^Wake_Loop_App)(data)
			if container_begin(ui, .Root, label="wake-loop", key="wake-loop", style=layout_style(.Column, grow=1)) == 0 { return }
			text(ui, fmt.tprintf("Shown: %d", app.shown), key=key_string("wake-loop-text"))
			container_end(ui)
		},
		on_wake=proc(data: rawptr, rt: ^Runtime) {
			app := (^Wake_Loop_App)(data)
			app.wakes += 1
			if app.streaming { app.shown += 1 }
		},
		wake_update_policy=.Invalidate_Root,
		post_wake_data=rawptr(app), post_wake=proc(data: rawptr) -> bool { return true },
	}) != .Ok { return false }
	_ = hosted_runtime_step(host, 1)
	_ = hosted_runtime_frame_submission_succeeded(host)
	return true
}

@(test)
test_wake_loop_reports_wakes_that_change_nothing :: proc(t: ^testing.T) {
	host: Hosted_Runtime
	app: Wake_Loop_App
	if !testing.expect(t, wake_loop_open(&host, &app)) { return }
	defer hosted_runtime_destroy(&host)
	rt, _ := hosted_runtime_borrow(&host)
	wake_loop_run(&host, WAKE_LOOP_REPORT_AFTER, 1_000_000)
	testing.expect(t, !rt.wake_loop.reported, "one short of the threshold")
	wake_loop_run(&host, 2, 1_000_000)
	testing.expect(t, rt.wake_loop.reported)
	testing.expect(t, !rt.hard_error, "a report is not a hard error")
	// Nothing is throttled after the report.
	renders := rt.stats.frames_built
	wake_loop_run(&host, 10, 1_000_000)
	testing.expect_value(t, rt.stats.frames_built-renders, u64(10))
	testing.expect_value(t, app.wakes, WAKE_LOOP_REPORT_AFTER+12)
}

@(test)
test_wake_loop_ignores_streaming_results_and_slow_polling :: proc(t: ^testing.T) {
	for test_case in ([2]struct { streaming: bool, gap_ns: u64 }{
		{true, 1_000_000},
		{false, WAKE_LOOP_MAX_GAP_NS+1},
	}) {
		host: Hosted_Runtime
		app := Wake_Loop_App{streaming=test_case.streaming}
		if !testing.expect(t, wake_loop_open(&host, &app)) { return }
		defer hosted_runtime_destroy(&host)
		rt, _ := hosted_runtime_borrow(&host)
		wake_loop_run(&host, 4*WAKE_LOOP_REPORT_AFTER, test_case.gap_ns)
		testing.expectf(t, !rt.wake_loop.reported && rt.wake_loop.unchanged == 0,
			"streaming=%v gap=%d: unchanged=%d", test_case.streaming, test_case.gap_ns, rt.wake_loop.unchanged)
	}
}

@(test)
test_wake_loop_is_observed_by_wake_delivery_only_in_diagnostic_builds :: proc(t: ^testing.T) {
	host: Hosted_Runtime
	app: Wake_Loop_App
	if !testing.expect(t, wake_loop_open(&host, &app)) { return }
	defer hosted_runtime_destroy(&host)
	state, _ := hosted_runtime_get_state(&host)
	application_wake_deliver(&state.runtime, state.app_state, state.on_wake, state.wake_update_policy)
	testing.expect_value(t, state.runtime.wake_loop.seen, WAKE_LOOP_DIAGNOSTIC_ENABLED)
}
