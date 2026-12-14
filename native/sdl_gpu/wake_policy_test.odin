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

// Issue #309: native wake delivery. The waker keeps one SDL event queued per
// window, and application-owned accessibility actions reach on_wake.

WAKE_DELIVERY_FIELD_ID :: alicorn.Semantic_ID{namespace=309, value=1}

@(private="file")
Wake_Delivery_State :: struct {
	wakes, popped: int,
	rewake: Application_Waker,
}

@(private="file")
wake_delivery_callback :: proc(data: rawptr, rt: ^alicorn.Runtime) {
	state := cast(^Wake_Delivery_State)data
	state.wakes += 1
	for {
		event, found := alicorn.semantic_request_pop(rt)
		if !found { break }
		if event.id == WAKE_DELIVERY_FIELD_ID { state.popped += 1 }
		alicorn.semantic_request_event_destroy(rt, &event)
	}
	if state.rewake.wake != nil {
		waker := state.rewake
		state.rewake = {}
		application_wake(waker)
	}
}

@(private="file")
wake_delivery_describe :: proc(rt: ^alicorn.Runtime) -> bool {
	ui, should_build := alicorn.begin_frame(rt)
	if !should_build { return false }
	if alicorn.container_begin(&ui, .Root, label="wake-delivery", key="wake-delivery") != 0 {
		_ = alicorn.text_field(&ui, "seed", key="wake-delivery-field")
		_ = alicorn.semantic_describe_as(
			&ui, WAKE_DELIVERY_FIELD_ID, .Text_Field, "Field",
			actions=alicorn.semantic_actions_add({}, .Set_Value),
		)
		alicorn.container_end(&ui)
	}
	alicorn.end_frame(&ui)
	return true
}

// wake_delivery_queue_action stores one action where AccessKit's callback does,
// so the pump drains it through the production path.
@(private="file")
wake_delivery_queue_action :: proc(host: ^Native_Accessibility_Host) {
	sdl3.LockMutex(host.mutex)
	host.actions[host.action_write].semantic_id = WAKE_DELIVERY_FIELD_ID
	host.actions[host.action_write].action = .Set_Value
	host.action_write = (host.action_write+1)%len(host.actions)
	host.action_count += 1
	sdl3.UnlockMutex(host.mutex)
	_ = native_host_event_wake(host.host_waker)
}

@(private="file")
wake_delivery_queued :: proc(event_type: sdl3.EventType) -> int {
	return int(sdl3.PeepEvents(nil, 0, .PEEKEVENT, event_type, event_type))
}

@(test)
test_native_wake_delivery_is_bounded_and_covers_semantic_requests :: proc(t: ^testing.T) {
	sync.mutex_lock(&native_sdl_event_test_mutex)
	defer sync.mutex_unlock(&native_sdl_event_test_mutex)
	if !sdl3.Init(sdl3.INIT_EVENTS) {
		testing.expect(t, false, "SDL event subsystem should initialize")
		return
	}
	defer sdl3.Quit()
	wake_id, host_id := sdl3.RegisterEvents(1), sdl3.RegisterEvents(1)
	if wake_id == 0 || host_id == 0 { testing.expect(t, false, "SDL should register wake events"); return }
	waker_state := Native_Application_Waker{event_type=sdl3.EventType(wake_id), active=true}
	host_waker := Native_Host_Event_Waker{event_type=sdl3.EventType(host_id), active=true}
	waker := Application_Waker{data=rawptr(&waker_state), wake=native_application_wake}
	accessibility: Native_Accessibility_Host
	if !native_accessibility_host_init(&accessibility, &host_waker) {
		testing.expect(t, false, "accessibility queue should initialize"); return
	}
	defer native_accessibility_host_destroy(&accessibility)

	state := Wake_Delivery_State{}
	app := Application{state=rawptr(&state), on_wake=wake_delivery_callback, wake_update_policy=.Invalidate_Root}
	rt := alicorn.new_runtime(alicorn.Rect{0, 0, 320, 200}, alicorn.Runtime_Config{trace_capacity=8})
	defer alicorn.destroy_runtime(&rt)
	if !wake_delivery_describe(&rt) { testing.expect(t, false, "description should build"); return }
	pump :: proc(rt: ^alicorn.Runtime, app: ^Application, waker: ^Native_Application_Waker, host: ^Native_Accessibility_Host) {
		metrics := Window_Metrics{}
		quit := false
		logical, pixel, scale, text_input, composition: int
		app_text := ""
		pump_events(
			nil, rt, &metrics, &quit, &logical, &pixel, &scale, &text_input, &composition, &app_text,
			application=app,
			wake_event=waker.event_type, wake_event_enabled=true, application_waker=waker,
			host_wake_event=host.host_waker.event_type, host_wake_event_enabled=true,
			accessibility=host,
		)
	}

	// (a) N requests while one is queued are one SDL event and one callback.
	for _ in 0..<1000 { application_wake(waker) }
	testing.expect_value(t, wake_delivery_queued(waker_state.event_type), 1)
	pump(&rt, &app, &waker_state, &accessibility)
	testing.expect_value(t, state.wakes, 1)
	testing.expect_value(t, rt.stats.wake_root_invalidations, u64(1))

	// A request made after delivery, or while the callback runs, is not lost.
	// SDL may leave an event pushed by the callback for the next pump (Windows
	// and Linux do; macOS drains it in this one), so the host's next turn counts.
	state.rewake = waker
	application_wake(waker)
	pump(&rt, &app, &waker_state, &accessibility)
	testing.expect(t, state.wakes == 3 || wake_delivery_queued(waker_state.event_type) == 1,
		"a request made inside the callback is delivered or still queued, never lost")
	pump(&rt, &app, &waker_state, &accessibility)
	testing.expect_value(t, state.wakes, 3)
	testing.expect_value(t, wake_delivery_queued(waker_state.event_type), 0)

	// (b) An application-owned accessibility action reaches on_wake with the
	// same policy settle and cause as a worker wake.
	if !wake_delivery_describe(&rt) { testing.expect(t, false, "description should build"); return }
	wake_delivery_queue_action(&accessibility)
	cause_before := rt.cause_sequence
	pump(&rt, &app, &waker_state, &accessibility)
	testing.expect_value(t, state.wakes, 4)
	testing.expect_value(t, state.popped, 1)
	testing.expect(t, rt.invalidated && rt.cause_sequence > cause_before, "the delivery requests a description")

	// (c) A worker wake and an action in one turn share a callback, in either
	// queue order.
	application_wake(waker)
	wake_delivery_queue_action(&accessibility)
	pump(&rt, &app, &waker_state, &accessibility)
	testing.expect_value(t, state.wakes, 5)
	testing.expect_value(t, state.popped, 2)
	wake_delivery_queue_action(&accessibility)
	application_wake(waker)
	pump(&rt, &app, &waker_state, &accessibility)
	testing.expect_value(t, state.wakes, 6)
	testing.expect_value(t, state.popped, 3)

	// Without on_wake the event is still consumed, so the waker keeps working.
	silent := Application{state=rawptr(&state)}
	application_wake(waker)
	pump(&rt, &silent, &waker_state, &accessibility)
	application_wake(waker)
	testing.expect_value(t, wake_delivery_queued(waker_state.event_type), 1)
	pump(&rt, &app, &waker_state, &accessibility)
	testing.expect_value(t, state.wakes, 7)
}
