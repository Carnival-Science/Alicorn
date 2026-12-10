package alicorn_sdl_gpu

// Issue #304: the native event pump applies Application.wake_update_policy
// after Application.on_wake returns. The callback here only adopts data; it
// never invalidates, as a worker-result callback written against ui.run does.

import "core:sync"
import "core:testing"
import alicorn "../../runtime"
import "vendor:sdl3"

Wake_Policy_Test_State :: struct { wakes: int }

wake_policy_test_callback :: proc(data: rawptr, rt: ^alicorn.Runtime) {
	_ = rt
	state := cast(^Wake_Policy_Test_State)data
	state.wakes += 1
}

@(private="file")
wake_policy_pump :: proc(rt: ^alicorn.Runtime, app: ^Application, wake_event, host_event: sdl3.EventType) {
	metrics := Window_Metrics{}
	quit := false
	logical_resize_events, pixel_resize_events, scale_events: int
	text_input_events, composition_events: int
	app_text := ""
	wake_events: u64
	pump_events(
		nil, rt, &metrics, &quit,
		&logical_resize_events, &pixel_resize_events, &scale_events,
		&text_input_events, &composition_events, &app_text,
		application=app,
		wake_event=wake_event,
		wake_event_enabled=true,
		host_wake_event=host_event,
		host_wake_event_enabled=true,
		wake_events=&wake_events,
	)
}

@(private="file")
wake_policy_push :: proc(t: ^testing.T, event_type: sdl3.EventType, count: int) -> bool {
	for _ in 0..<count {
		event := sdl3.Event{type=event_type}
		if !sdl3.PushEvent(&event) {
			testing.expect(t, false, "the SDL wake event should enqueue")
			return false
		}
	}
	return true
}

@(test)
test_native_wake_policy_invalidates_once_per_burst_and_explicit_does_not :: proc(t: ^testing.T) {
	sync.mutex_lock(&native_sdl_event_test_mutex)
	defer sync.mutex_unlock(&native_sdl_event_test_mutex)
	if !sdl3.Init(sdl3.INIT_EVENTS) {
		testing.expect(t, false, "SDL event subsystem should initialize")
		return
	}
	defer sdl3.Quit()
	wake_id := sdl3.RegisterEvents(1)
	host_id := sdl3.RegisterEvents(1)
	if wake_id == 0 || host_id == 0 { testing.expect(t, false, "SDL should register wake events"); return }
	wake_event, host_event := sdl3.EventType(wake_id), sdl3.EventType(host_id)

	// Explicit (the host zero value): the callback ran, nothing was described.
	explicit_state := Wake_Policy_Test_State{}
	explicit_app := Application{state=rawptr(&explicit_state), on_wake=wake_policy_test_callback}
	explicit_rt := alicorn.new_runtime(alicorn.Rect{0, 0, 320, 200}, alicorn.Runtime_Config{trace_capacity=8})
	defer alicorn.destroy_runtime(&explicit_rt)
	explicit_rt.invalidated = false
	if !wake_policy_push(t, wake_event, 3) { return }
	wake_policy_pump(&explicit_rt, &explicit_app, wake_event, host_event)
	testing.expect_value(t, explicit_state.wakes, 3)
	testing.expect(t, !explicit_rt.invalidated, "the Explicit policy must preserve the low-level host contract")
	testing.expect_value(t, explicit_rt.stats.wake_root_invalidations, u64(0))

	// Invalidate_Root: a burst of wake events in one pump is one invalidation, and
	// every callback still ran once.
	root_state := Wake_Policy_Test_State{}
	root_app := Application{state=rawptr(&root_state), on_wake=wake_policy_test_callback, wake_update_policy=.Invalidate_Root}
	root_rt := alicorn.new_runtime(alicorn.Rect{0, 0, 320, 200}, alicorn.Runtime_Config{trace_capacity=8})
	defer alicorn.destroy_runtime(&root_rt)
	root_rt.invalidated = false
	if !wake_policy_push(t, wake_event, 5) { return }
	wake_policy_pump(&root_rt, &root_app, wake_event, host_event)
	testing.expect_value(t, root_state.wakes, 5)
	testing.expect(t, root_rt.invalidated, "an ordinary wake callback must request a description")
	testing.expect_value(t, root_rt.stats.application_wake_callbacks, u64(5))
	testing.expect_value(t, root_rt.stats.wake_root_invalidations, u64(1))

	// A host-only wake (chrome redraw, appearance) is not an application wake.
	root_rt.invalidated = false
	if !wake_policy_push(t, host_event, 2) { return }
	wake_policy_pump(&root_rt, &root_app, wake_event, host_event)
	testing.expect_value(t, root_state.wakes, 5)
	testing.expect(t, !root_rt.invalidated, "a host wake must not invalidate application content")
	testing.expect_value(t, root_rt.stats.wake_root_invalidations, u64(1))

	// An explicit narrower invalidation made before the wake is not overridden.
	alicorn.invalidate_root(&root_rt, "caller invalidated first")
	before := root_rt.stats.wake_root_invalidations
	if !wake_policy_push(t, wake_event, 1) { return }
	wake_policy_pump(&root_rt, &root_app, wake_event, host_event)
	testing.expect_value(t, root_rt.stats.wake_root_invalidations, before)
	testing.expect_value(t, root_state.wakes, 6)
}
