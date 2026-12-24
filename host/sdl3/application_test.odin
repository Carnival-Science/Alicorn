#+build !js

package sdl3_host

import "core:strings"
import "core:sync"
import "core:testing"
import alicorn "alicorn:runtime"
import presentation_host "alicorn:host/presentation"
import "vendor:sdl3"

// SDL's event subsystem is a process-global with an unsynchronized init count and
// one shared queue. The test runner executes tests on several threads, so
// concurrent InitSubSystem/QuitSubSystem pairs intermittently left the queue
// uninitialized (PushEvent failed) or dropped a queued event. Every test that
// initializes SDL events takes this lock for its whole body.
sdl3_events_test_lock: sync.Mutex

SDL3_WebGPU_Application_Wake_Test_State :: struct {
	waker: alicorn.Hosted_Waker,
	wake_count: int,
	close_requests: int,
	close_result: alicorn.Hosted_Close_Result,
	file_drops: int,
	drop_path: string,
	last_dpi: f32,
}

SDL3_WAKE_TEST_FIELD_ID :: alicorn.Semantic_ID{namespace=309, value=1}

sdl3_webgpu_application_wake_test_close :: proc(
	data: rawptr,
	_rt: ^alicorn.Runtime,
) -> alicorn.Hosted_Close_Result {
	state := cast(^SDL3_WebGPU_Application_Wake_Test_State)data
	state.close_requests += 1
	return state.close_result
}

sdl3_webgpu_application_wake_test_render :: proc(
	data: rawptr,
	ui: ^alicorn.UI,
	_width, _height: int,
	dpi: f32,
) {
	state := cast(^SDL3_WebGPU_Application_Wake_Test_State)data
	if state != nil { state.last_dpi = dpi }
	if alicorn.container_begin(ui, .Root, label="wake-test", key="wake-test") == 0 { return }
	_ = alicorn.text_field(ui, "seed", key="wake-test-field")
	_ = alicorn.semantic_describe_as(
		ui, SDL3_WAKE_TEST_FIELD_ID, .Text_Field, "Field",
		actions=alicorn.semantic_actions_add({}, .Set_Value),
	)
	alicorn.container_end(ui)
}

sdl3_webgpu_application_wake_test_start :: proc(data: rawptr, waker: alicorn.Hosted_Waker) {
	state := cast(^SDL3_WebGPU_Application_Wake_Test_State)data
	state.waker, _ = alicorn.hosted_waker_clone(waker)
}

sdl3_webgpu_application_wake_test_on_wake :: proc(data: rawptr, _rt: ^alicorn.Runtime) {
	state := cast(^SDL3_WebGPU_Application_Wake_Test_State)data
	state.wake_count += 1
}

sdl3_webgpu_application_wake_test_file_drop :: proc(data: rawptr, _rt: ^alicorn.Runtime, path: string) {
	state := cast(^SDL3_WebGPU_Application_Wake_Test_State)data
	state.file_drops += 1
	state.drop_path = path
}

@(test)
test_sdl3_webgpu_application_routes_drop_file_events :: proc(t: ^testing.T) {
	sync.mutex_lock(&sdl3_events_test_lock)
	defer sync.mutex_unlock(&sdl3_events_test_lock)
	if !sdl3.InitSubSystem(sdl3.INIT_EVENTS) {
		testing.expect(t, false, "SDL event subsystem must initialize for the file-drop test")
		return
	}
	defer sdl3.QuitSubSystem(sdl3.INIT_EVENTS)
	wake_event := sdl3.EventType(sdl3.RegisterEvents(1))
	if wake_event == {} {
		testing.expect(t, false, "SDL must register the hosted wake event")
		return
	}
	application := SDL3_WebGPU_Application{
		wake_event_type=wake_event,
		initialized=true,
	}
	state := SDL3_WebGPU_Application_Wake_Test_State{}
	config := alicorn.Hosted_Runtime_Config{
		state=rawptr(&state),
		logical_width=160,
		logical_height=100,
		pixel_width=160,
		pixel_height=100,
		dpi_scale=1,
		post_wake_data=rawptr(&application),
		post_wake=sdl3_webgpu_application_post_wake,
		render=sdl3_webgpu_application_wake_test_render,
		on_file_drop=sdl3_webgpu_application_wake_test_file_drop,
	}
	if status := alicorn.hosted_runtime_init(&application.hosted, config); status != .Ok {
		testing.expect(t, false, "Hosted_Runtime must initialize before the drop event")
		return
	}
	defer alicorn.hosted_runtime_destroy(&application.hosted)

	drop_path := "C:/alicorn/host-drop.txt"
	path_buffer: [64]u8
	copy(path_buffer[:], drop_path)
	path_buffer[len(drop_path)] = 0
	drop_event: sdl3.Event
	drop_event.type = .DROP_FILE
	drop_event.drop.commonEvent.type = .DROP_FILE
	drop_event.drop.windowID = 0
	drop_event.drop.data = cstring(rawptr(&path_buffer[0]))
	if !sdl3.PushEvent(&drop_event) {
		testing.expect(t, false, "the synthetic SDL drop event must enqueue")
		return
	}
	queued: sdl3.Event
	observed := sdl3.PeepEvents(&queued, 1, .GETEVENT, .DROP_FILE, .DROP_FILE) == 1
	result: SDL3_WebGPU_Application_Event_Result
	if observed {
		result = sdl3_webgpu_application_handle_event(&application, queued)
	}
	step := alicorn.hosted_runtime_step(&application.hosted, 1)
	testing.expect(t, observed && result == .Handled && state.file_drops == 1 &&
		state.drop_path == drop_path,
		"SDL_EVENT_DROP_FILE pushed through SDL's queue reaches the hosted application callback with the exact path")
	testing.expect(t, step.description_built,
		"a routed drop invalidates the hosted application description")
}

@(test)
test_sdl3_webgpu_application_delivers_posted_wake_on_registered_event :: proc(t: ^testing.T) {
	sync.mutex_lock(&sdl3_events_test_lock)
	defer sync.mutex_unlock(&sdl3_events_test_lock)
	if !sdl3.InitSubSystem(sdl3.INIT_EVENTS) {
		testing.expect(t, false, "SDL event subsystem must initialize for the native wake event test")
		return
	}
	defer sdl3.QuitSubSystem(sdl3.INIT_EVENTS)

	wake_event := sdl3.EventType(sdl3.RegisterEvents(1))
	if wake_event == {} {
		testing.expect(t, false, "SDL must register a user event for Hosted_Waker delivery")
		return
	}
	application := SDL3_WebGPU_Application{
		wake_event_type=wake_event,
		initialized=true,
	}
	state: SDL3_WebGPU_Application_Wake_Test_State
	config := alicorn.Hosted_Runtime_Config{
		state=rawptr(&state),
		logical_width=160,
		logical_height=100,
		pixel_width=160,
		pixel_height=100,
		dpi_scale=1,
		post_wake_data=rawptr(&application),
		post_wake=sdl3_webgpu_application_post_wake,
		render=sdl3_webgpu_application_wake_test_render,
		on_start=sdl3_webgpu_application_wake_test_start,
		on_wake=sdl3_webgpu_application_wake_test_on_wake,
	}
	if status := alicorn.hosted_runtime_init(&application.hosted, config); status != .Ok {
		testing.expect(t, false, "Hosted_Runtime must initialize before the event is posted")
		return
	}
	defer alicorn.hosted_runtime_destroy(&application.hosted)
	defer alicorn.hosted_waker_release(&state.waker)

	posted := alicorn.hosted_waker_notify(state.waker)
	delivery: SDL3_WebGPU_Application_Event_Result
	event: sdl3.Event
	observed := sdl3.PeepEvents(&event, 1, .GETEVENT, wake_event, wake_event) == 1
	if observed {
		delivery = sdl3_webgpu_application_handle_event(&application, event)
	}
	testing.expect(t, posted && observed && delivery == .Wake && state.wake_count == 1,
		"SDL3 consumes the queued Hosted_Waker event and delivers on_wake on the owner thread")

	// Issue #309: a worker wake and an application-owned semantic request that
	// meet in one SDL wake event share one on_wake call.
	rt, _ := alicorn.hosted_runtime_borrow(&application.hosted)
	_ = alicorn.hosted_runtime_step(&application.hosted, 1)
	posted = alicorn.hosted_waker_notify(state.waker)
	requested := alicorn.semantic_action_request(rt, SDL3_WAKE_TEST_FIELD_ID, .Set_Value, text_value="assistive value")
	if sdl3.PeepEvents(&event, 1, .GETEVENT, wake_event, wake_event) == 1 {
		delivery = sdl3_webgpu_application_handle_event(&application, event)
	}
	testing.expect(t, posted && requested && delivery == .Wake)
	testing.expect_value(t, state.wake_count, 2)

	// An action alone arrives on the same SDL event through the adapter's waker.
	requested = alicorn.semantic_action_request(rt, SDL3_WAKE_TEST_FIELD_ID, .Set_Value, text_value="second value")
	delivery = sdl3_webgpu_application_handle_event(&application, sdl3.Event{type=wake_event})
	testing.expect(t, requested && delivery == .Wake)
	testing.expect_value(t, state.wake_count, 3)
}


@(test)
test_sdl3_webgpu_application_defers_and_allows_window_close :: proc(t: ^testing.T) {
	wake_event := sdl3.EventType(sdl3.RegisterEvents(1))
	if wake_event == {} {
		testing.expect(t, false, "SDL must register a user event for the close-deferral test")
		return
	}
	application := SDL3_WebGPU_Application{
		wake_event_type=wake_event,
		window_id=sdl3.WindowID(77),
		initialized=true,
	}
	state := SDL3_WebGPU_Application_Wake_Test_State{close_result=.Defer}
	config := alicorn.Hosted_Runtime_Config{
		state=rawptr(&state),
		logical_width=160,
		logical_height=100,
		pixel_width=160,
		pixel_height=100,
		dpi_scale=1,
		post_wake_data=rawptr(&application),
		post_wake=sdl3_webgpu_application_post_wake,
		render=sdl3_webgpu_application_wake_test_render,
		on_close_requested=sdl3_webgpu_application_wake_test_close,
	}
	if status := alicorn.hosted_runtime_init(&application.hosted, config); status != .Ok {
		testing.expect(t, false, "Hosted_Runtime must initialize before the close event")
		return
	}
	defer alicorn.hosted_runtime_destroy(&application.hosted)

	close_event: sdl3.Event
	close_event.type = .WINDOW_CLOSE_REQUESTED
	close_event.window.windowID = sdl3.WindowID(77)
	result := sdl3_webgpu_application_handle_event(&application, close_event)
	testing.expect(t, result == .Close_Deferred && state.close_requests == 1,
		"a deferred close request must not produce Close_Requested")

	state.close_result = .Allow
	result = sdl3_webgpu_application_handle_event(&application, close_event)
	testing.expect(t, result == .Close_Requested && state.close_requests == 2,
		"allowing the second close request must produce Close_Requested")
}

// sdl3_webgpu_application_apply_metrics is the measurement adoption that a real
// SDL window event (and a synthetic WM_DPICHANGED harness) feeds. It must keep
// the application-facing display scale separate from the drawable ratio and
// publish both to the presenter/runtime coherently.
@(test)
test_sdl3_webgpu_application_apply_metrics_separates_display_scale_from_drawable_ratio :: proc(t: ^testing.T) {
	application := SDL3_WebGPU_Application{initialized=true, visible=true}
	state: SDL3_WebGPU_Application_Wake_Test_State
	config := alicorn.Hosted_Runtime_Config{
		state=rawptr(&state),
		logical_width=160,
		logical_height=100,
		pixel_width=160,
		pixel_height=100,
		dpi_scale=1,
		post_wake_data=rawptr(&application),
		post_wake=sdl3_webgpu_application_post_wake,
		render=sdl3_webgpu_application_wake_test_render,
	}
	if status := alicorn.hosted_runtime_init(&application.hosted, config); status != .Ok {
		testing.expect(t, false, "Hosted_Runtime must initialize before metric adoption")
		return
	}
	defer alicorn.hosted_runtime_destroy(&application.hosted)

	fallback_density, fallback_scale := sdl3_webgpu_application_window_scales(nil, 0, 0)
	testing.expect(t, fallback_density == 1 && fallback_scale == 1,
		"a windowless test application must fall back to a coherent unit scale")

	result := sdl3_webgpu_application_apply_metrics(&application, 160, 100, 240, 150, 1.5, 1.5)
	testing.expect(t, result == .Ok, "a per-monitor measurement must be accepted")
	testing.expect(t, application.pixel_density == 1.5 && application.display_scale == 1.5 &&
		application.dpi_scale == 1.5,
		"drawable ratio and display scale must both be published when they agree")
	testing.expect(t, application.last_logical_width == 160 && application.last_pixel_width == 240 &&
		application.last_pixel_height == 150,
		"the adopted measurement must be retained for diagnostics")
	_ = alicorn.hosted_runtime_step(&application.hosted, 1)
	rt, _ := alicorn.hosted_runtime_borrow(&application.hosted)
	testing.expect(t, state.last_dpi == 1.5 &&
		rt.presentation_scale_x == 1.5 && rt.presentation_scale_y == 1.5,
		"the application must receive display scale while presentation follows the drawable")

	// A content-scale change without a drawable change is still a description
	// trigger, but the device grid keeps using the drawable ratio.
	result = sdl3_webgpu_application_apply_metrics(&application, 160, 100, 240, 150, 1.5, 1.25)
	testing.expect(t, result == .Ok, "a metadata-only scale change must be accepted")
	testing.expect(t, application.pixel_density == 1.5 && application.display_scale == 1.25,
		"display scale must update independently of the drawable ratio")
	step := alicorn.hosted_runtime_step(&application.hosted, 2)
	rt, _ = alicorn.hosted_runtime_borrow(&application.hosted)
	testing.expect(t, step.description_built && state.last_dpi == 1.25,
		"metadata scale changes must rebuild the description with the new display scale")
	testing.expect(t, rt.presentation_scale_x == 1.5 && rt.presentation_scale_y == 1.5,
		"the presentation scale must not adopt the display value when the drawable ratio differs")

	// Drawable ratios are independent by axis: platform surfaces can round the
	// width and height to different pixel dimensions even at one display scale.
	result = sdl3_webgpu_application_apply_metrics(&application, 160, 100, 240, 175, 1.5, 1.25)
	rt, _ = alicorn.hosted_runtime_borrow(&application.hosted)
	testing.expect(t, result == .Ok && rt.presentation_scale_x == 1.5 && rt.presentation_scale_y == 1.75 &&
		alicorn.display_scale(rt) == 1.25,
		"independent drawable X/Y ratios must remain separate from the host display scale")

	// Invalid platform values fall back to the drawable ratio rather than
	// publishing a zero or NaN scale into the application description.
	result = sdl3_webgpu_application_apply_metrics(&application, 160, 100, 320, 200, 0, 0)
	testing.expect(t, result == .Ok && application.pixel_density == 2 && application.display_scale == 2,
		"zero platform scales must fall back to the drawable ratio")
}

@(test)
test_sdl3_webgpu_window_flags_renderable_requires_a_visible_window :: proc(t: ^testing.T) {
	testing.expect(t, sdl3_webgpu_window_flags_renderable({}),
		"a plain visible window is renderable")
	testing.expect(t, sdl3_webgpu_window_flags_renderable(sdl3.WindowFlags{.INPUT_FOCUS, .MOUSE_FOCUS}),
		"focus flags do not change presentation availability")
	for unavailable in ([3]sdl3.WindowFlags{{.HIDDEN}, {.MINIMIZED}, {.OCCLUDED}}) {
		testing.expect(t, !sdl3_webgpu_window_flags_renderable(unavailable),
			"hidden, minimized, and occluded windows must suspend presentation")
	}
	testing.expect(t, !sdl3_webgpu_window_flags_renderable(sdl3.WindowFlags{.OCCLUDED, .RESIZABLE}),
		"one unavailable flag is enough to suspend presentation")
}

// A hosted surface is demand-driven: after it acknowledges its last frame it
// reports no further work. macOS empties the drawable when a window re-enters
// the visible set and only asks for a redraw with SDL_EVENT_WINDOW_EXPOSED, so
// that event must republish the retained display without an application change.
@(test)
test_sdl3_webgpu_application_exposed_event_republishes_a_settled_surface :: proc(t: ^testing.T) {
	sync.mutex_lock(&sdl3_events_test_lock)
	defer sync.mutex_unlock(&sdl3_events_test_lock)
	if !sdl3.InitSubSystem(sdl3.INIT_EVENTS) {
		testing.expect(t, false, "SDL event subsystem must initialize for the exposure test")
		return
	}
	defer sdl3.QuitSubSystem(sdl3.INIT_EVENTS)
	wake_event := sdl3.EventType(sdl3.RegisterEvents(1))
	if wake_event == {} {
		testing.expect(t, false, "SDL must register the hosted wake event")
		return
	}
	application := SDL3_WebGPU_Application{
		wake_event_type=wake_event,
		initialized=true,
		visible=true,
		last_logical_width=160,
		last_logical_height=100,
		last_pixel_width=160,
		last_pixel_height=100,
	}
	state := SDL3_WebGPU_Application_Wake_Test_State{}
	config := alicorn.Hosted_Runtime_Config{
		state=rawptr(&state),
		logical_width=160,
		logical_height=100,
		pixel_width=160,
		pixel_height=100,
		dpi_scale=1,
		post_wake_data=rawptr(&application),
		post_wake=sdl3_webgpu_application_post_wake,
		render=sdl3_webgpu_application_wake_test_render,
	}
	if status := alicorn.hosted_runtime_init(&application.hosted, config); status != .Ok {
		testing.expect(t, false, "Hosted_Runtime must initialize before the exposure test")
		return
	}
	defer alicorn.hosted_runtime_destroy(&application.hosted)

	first := alicorn.hosted_runtime_step(&application.hosted, 1)
	testing.expect(t, first.description_built, "the first step builds the initial description")
	_ = alicorn.hosted_runtime_frame_submission_succeeded(&application.hosted)
	settled := alicorn.hosted_runtime_step(&application.hosted, 2)
	testing.expect(t, !settled.render_required,
		"an acknowledged surface reports no presentation work before an exposure")

	exposed: sdl3.Event
	exposed.type = .WINDOW_EXPOSED
	exposed.window.windowID = application.window_id
	result := sdl3_webgpu_application_handle_event(&application, exposed)
	testing.expect(t, result == .Handled, "an exposure is a handled window event")
	repaint := alicorn.hosted_runtime_step(&application.hosted, 3)
	testing.expect(t, repaint.render_required && !repaint.description_built,
		"an exposed window must present the retained display without rebuilding the application description")
}

// A window that leaves and re-enters the visible set on macOS reports
// occlusion/exposure, not a minimize/restore pair. Suspending on occlusion and
// re-deriving visibility on exposure keeps the surface recoverable, including
// after the latched visibility was cleared.
@(test)
test_sdl3_webgpu_application_occlusion_suspends_and_exposure_resumes :: proc(t: ^testing.T) {
	sync.mutex_lock(&sdl3_events_test_lock)
	defer sync.mutex_unlock(&sdl3_events_test_lock)
	if !sdl3.InitSubSystem(sdl3.INIT_EVENTS) {
		testing.expect(t, false, "SDL event subsystem must initialize for the occlusion test")
		return
	}
	defer sdl3.QuitSubSystem(sdl3.INIT_EVENTS)
	wake_event := sdl3.EventType(sdl3.RegisterEvents(1))
	if wake_event == {} {
		testing.expect(t, false, "SDL must register the hosted wake event")
		return
	}
	application := SDL3_WebGPU_Application{
		wake_event_type=wake_event,
		initialized=true,
		visible=true,
		last_logical_width=160,
		last_logical_height=100,
		last_pixel_width=160,
		last_pixel_height=100,
	}
	state := SDL3_WebGPU_Application_Wake_Test_State{}
	config := alicorn.Hosted_Runtime_Config{
		state=rawptr(&state),
		logical_width=160,
		logical_height=100,
		pixel_width=160,
		pixel_height=100,
		dpi_scale=1,
		post_wake_data=rawptr(&application),
		post_wake=sdl3_webgpu_application_post_wake,
		render=sdl3_webgpu_application_wake_test_render,
	}
	if status := alicorn.hosted_runtime_init(&application.hosted, config); status != .Ok {
		testing.expect(t, false, "Hosted_Runtime must initialize before the occlusion test")
		return
	}
	defer alicorn.hosted_runtime_destroy(&application.hosted)

	occluded: sdl3.Event
	occluded.type = .WINDOW_OCCLUDED
	occluded.window.windowID = application.window_id
	testing.expect(t, sdl3_webgpu_application_handle_event(&application, occluded) == .Handled,
		"occlusion is a handled window event")
	testing.expect(t, !application.visible && application.occluded,
		"an occluded window must suspend presentation and record the occlusion")
	_ = alicorn.hosted_runtime_step(&application.hosted, 1)
	hidden_step := alicorn.hosted_runtime_step(&application.hosted, 2)
	testing.expect(t, !hidden_step.render_required,
		"an occluded window must not present")

	exposed: sdl3.Event
	exposed.type = .WINDOW_EXPOSED
	exposed.window.windowID = application.window_id
	testing.expect(t, sdl3_webgpu_application_handle_event(&application, exposed) == .Handled,
		"exposure is a handled window event")
	testing.expect(t, application.visible && !application.occluded,
		"an exposure must restore the latched visibility")
	_ = alicorn.hosted_runtime_step(&application.hosted, 3)
	resumed := alicorn.hosted_runtime_step(&application.hosted, 4)
	testing.expect(t, resumed.render_required,
		"an exposed window must present the retained display again")
}

// The Windows minimize/restore pair is the validated cross-platform reference:
// minimizing suspends presentation, and restoring republishes the retained
// display exactly once. An exposure handler that repainted on every idle turn
// would regress this path into a permanent animation.
@(test)
test_sdl3_webgpu_application_minimize_restore_republishes_once :: proc(t: ^testing.T) {
	sync.mutex_lock(&sdl3_events_test_lock)
	defer sync.mutex_unlock(&sdl3_events_test_lock)
	if !sdl3.InitSubSystem(sdl3.INIT_EVENTS) {
		testing.expect(t, false, "SDL event subsystem must initialize for the restore test")
		return
	}
	defer sdl3.QuitSubSystem(sdl3.INIT_EVENTS)
	wake_event := sdl3.EventType(sdl3.RegisterEvents(1))
	if wake_event == {} {
		testing.expect(t, false, "SDL must register the hosted wake event")
		return
	}
	application := SDL3_WebGPU_Application{
		wake_event_type=wake_event,
		initialized=true,
		visible=true,
		last_logical_width=160,
		last_logical_height=100,
		last_pixel_width=160,
		last_pixel_height=100,
	}
	state := SDL3_WebGPU_Application_Wake_Test_State{}
	config := alicorn.Hosted_Runtime_Config{
		state=rawptr(&state),
		logical_width=160,
		logical_height=100,
		pixel_width=160,
		pixel_height=100,
		dpi_scale=1,
		post_wake_data=rawptr(&application),
		post_wake=sdl3_webgpu_application_post_wake,
		render=sdl3_webgpu_application_wake_test_render,
	}
	if status := alicorn.hosted_runtime_init(&application.hosted, config); status != .Ok {
		testing.expect(t, false, "Hosted_Runtime must initialize before the restore test")
		return
	}
	defer alicorn.hosted_runtime_destroy(&application.hosted)

	_ = alicorn.hosted_runtime_step(&application.hosted, 1)
	_ = alicorn.hosted_runtime_frame_submission_succeeded(&application.hosted)
	if settled := alicorn.hosted_runtime_step(&application.hosted, 2); settled.render_required {
		testing.expect(t, false, "the surface must be idle before the minimize/restore pair")
		return
	}

	minimized: sdl3.Event
	minimized.type = .WINDOW_MINIMIZED
	minimized.window.windowID = application.window_id
	testing.expect(t, sdl3_webgpu_application_handle_event(&application, minimized) == .Handled &&
		!application.visible, "a minimized window suspends presentation")
	hidden := alicorn.hosted_runtime_step(&application.hosted, 3)
	testing.expect(t, !hidden.render_required, "a minimized window must not present")

	restored: sdl3.Event
	restored.type = .WINDOW_RESTORED
	restored.window.windowID = application.window_id
	testing.expect(t, sdl3_webgpu_application_handle_event(&application, restored) == .Handled &&
		application.visible, "a restored window resumes presentation")
	restore_frame := alicorn.hosted_runtime_step(&application.hosted, 4)
	testing.expect(t, restore_frame.render_required,
		"restoring must publish one retained repaint")
	_ = alicorn.hosted_runtime_frame_submission_succeeded(&application.hosted)
	after := alicorn.hosted_runtime_step(&application.hosted, 5)
	testing.expect(t, !after.render_required,
		"the restored surface must settle again instead of presenting every turn")
}

@(test)
test_sdl3_webgpu_application_color_scheme_joins_the_runtime_preferences :: proc(t: ^testing.T) {
	application := SDL3_WebGPU_Application{initialized=true}
	if alicorn.hosted_runtime_init(&application.hosted, alicorn.Hosted_Runtime_Config{
		logical_width=160, logical_height=100, pixel_width=160, pixel_height=100, dpi_scale=1,
		appearance={text_scale=1.5, text_scale_known=true},
		post_wake=proc(data: rawptr) -> bool { return true },
		render=proc(data: rawptr, ui: ^alicorn.UI, _, _: int, _: f32) {},
	}) != .Ok {
		testing.expect(t, false, "Hosted_Runtime must initialize before the theme change")
		return
	}
	defer alicorn.hosted_runtime_destroy(&application.hosted)
	testing.expect(t, sdl3_webgpu_application_set_color_scheme(&application, .DARK) == .Ok, "the host adopts a theme change")
	rt, _ := alicorn.hosted_runtime_borrow(&application.hosted)
	root := alicorn.style_root_accessibility_observation_get(rt)
	testing.expect(t, root.color_scheme == .Dark && root.text_scale == 1.5,
		"a theme change leaves the other preferences alone")
}

@(test)
test_sdl3_webgpu_smoke_timeout_names_the_unmet_condition :: proc(t: ^testing.T) {
	results: [presentation_host.Hosted_Surface_Result]u64
	results[.Hidden] = 62
	hidden := sdl3_webgpu_run_smoke_timeout_reason(false, false, true, true, false, results)
	testing.expect(t, strings.contains(hidden, "no frame was presented") && strings.contains(hidden, "Hidden=62") &&
		strings.contains(hidden, "not visible"), hidden)
	stuck := sdl3_webgpu_run_smoke_timeout_reason(false, true, true, true, true, results)
	testing.expect(t, strings.contains(stuck, "GPU work never finished"), stuck)
}
