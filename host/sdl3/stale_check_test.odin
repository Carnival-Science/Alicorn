#+build !js

package sdl3_host

import "core:testing"
import alicorn "alicorn:runtime"
import host_stale_check "alicorn:host/stale_check"
import "vendor:sdl3"

SDL3_WebGPU_Stale_Test_State :: struct { value, name: int, builds: int, after_frames: int }

@(private="file")
stale_test_render :: proc(data: rawptr, ui: ^alicorn.UI, _, _: int, _: f32) {
	state := cast(^SDL3_WebGPU_Stale_Test_State)data
	state.builds += 1
	if alicorn.container_begin(ui, .Root, key="root", style=alicorn.layout_style(.Column, grow=1)) == 0 { return }
	alicorn.container_begin(ui, .Container, key="row",
		style=alicorn.layout_style(.Row, height=20),
		color=alicorn.Color{0, 0, 0, 1} if state.value == 0 else alicorn.Color{1, 1, 1, 1})
	_ = alicorn.semantic_description(ui, .Group, "result" if state.name == 0 else "renamed")
	alicorn.container_end(ui)
	alicorn.container_end(ui)
}

// Bring a window to the state the host loop sleeps in: described and submitted.
@(private="file")
stale_test_settle :: proc(application: ^SDL3_WebGPU_Application) {
	_ = alicorn.hosted_runtime_step(&application.hosted, u64(sdl3.GetTicksNS()))
	_ = alicorn.hosted_runtime_step(&application.hosted, u64(sdl3.GetTicksNS()))
	_ = alicorn.hosted_runtime_frame_submission_succeeded(&application.hosted)
}

// The WebGPU host runs this just before it blocks for input. It must find a
// change nobody declared, leave an idle application alone, hold to its rate
// limit, and ask for a frame only when it repaired something.
@(test)
test_sdl3_webgpu_stale_check_runs_once_per_delivered_cause :: proc(t: ^testing.T) {
	application := SDL3_WebGPU_Application{initialized=true}
	app: SDL3_WebGPU_Stale_Test_State
	config := alicorn.Hosted_Runtime_Config{
		state=rawptr(&app),
		logical_width=320, logical_height=200, pixel_width=320, pixel_height=200, dpi_scale=1,
		post_wake=proc(_: rawptr) -> bool { return true },
		render=stale_test_render,
		on_after_frame=proc(data: rawptr, _: ^alicorn.Runtime) {
			(cast(^SDL3_WebGPU_Stale_Test_State)data).after_frames += 1
		},
		wake_update_policy=.Explicit,
	}
	if !testing.expect_value(t, alicorn.hosted_runtime_init(&application.hosted, config), alicorn.Hosted_Runtime_Status.Ok) { return }
	defer alicorn.hosted_runtime_destroy(&application.hosted)
	rt, _ := alicorn.hosted_runtime_borrow(&application.hosted)
	check: host_stale_check.State
	host_stale_check.init(&check)
	defer host_stale_check.destroy(&check)
	window: host_stale_check.Window
	start := u64(1_000_000_000)

	remaining, redraw := sdl3_webgpu_stale_check_before_wait(&check, &window, &application, start)
	testing.expect(t, check.checks == 0 && remaining == 0 && !redraw, "a window with pending work is not checked")

	stale_test_settle(&application)
	_, redraw = sdl3_webgpu_stale_check_before_wait(&check, &window, &application, start)
	testing.expect(t, check.checks == 1 && len(check.reported) == 0, "a current screen passes")
	testing.expect(t, app.after_frames == app.builds, "the check runs after-frame work like any description")
	stale_test_settle(&application)

	builds := app.builds
	remaining, redraw = sdl3_webgpu_stale_check_before_wait(&check, &window, &application, start+10*host_stale_check.INTERVAL_NS)
	testing.expect(t, app.builds == builds && check.checks == 1 && remaining == 0 && !redraw,
		"nothing was delivered, so an idle application is not described")

	app.value = 7
	alicorn.cause_end(rt, alicorn.cause_begin(rt, .Async_Wake, "application wake event"))
	remaining, redraw = sdl3_webgpu_stale_check_before_wait(&check, &window, &application, start+host_stale_check.INTERVAL_NS/2)
	testing.expect(t, remaining == host_stale_check.INTERVAL_NS/2 && !redraw && check.checks == 1,
		"a second check waits out the interval, and the host learns how long that is")
	_, redraw = sdl3_webgpu_stale_check_before_wait(&check, &window, &application, start+host_stale_check.INTERVAL_NS)
	testing.expect(t, check.checks == 2 && len(check.reported) == 1 && redraw,
		"the undeclared change is reported and its repair is drawn before the host sleeps")

	// The repair must not count as a new cause, or an idle window would be
	// checked four times a second.
	stale_test_settle(&application)
	builds = app.builds
	_, redraw = sdl3_webgpu_stale_check_before_wait(&check, &window, &application, start+10*host_stale_check.INTERVAL_NS)
	testing.expect(t, app.builds == builds && check.checks == 2 && !redraw, "the repair does not cause another check")

	// A repair that only changes accessibility draws nothing, but the host still
	// has to take the turn that sends it.
	app.name = 1
	alicorn.cause_end(rt, alicorn.cause_begin(rt, .Async_Wake, "application wake event"))
	_, redraw = sdl3_webgpu_stale_check_before_wait(&check, &window, &application, start+20*host_stale_check.INTERVAL_NS)
	testing.expect(t, redraw && !alicorn.frame_needs_submission(rt), "an accessibility-only repair is sent before the host sleeps")
}
