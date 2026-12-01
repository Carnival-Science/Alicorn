package alicorn_sdl_gpu

import "core:sync"
import "core:testing"
import alicorn "../../runtime"
import "vendor:sdl3"

Native_Scoped_Capture_Test_State :: struct {
	owner: alicorn.Node_ID,
	button: alicorn.Node_ID,
	capture_claims: int,
	button_clicked: bool,
	legacy_pointer_calls: int,
	drag_calls: int,
	events: [dynamic]alicorn.Interaction_Event,
}

native_scoped_capture_test_build :: proc(
	data: rawptr,
	rt: ^alicorn.Runtime,
	logical_width, logical_height: int,
	_dpi_scale: f32,
) -> alicorn.Node_ID {
	state := cast(^Native_Scoped_Capture_Test_State)data
	ui, should_build := alicorn.begin_frame(rt)
	if !should_build { return 0 }
	root := alicorn.container_begin_simple(&ui, .Root, label="native-scoped-capture-root",
		key="native-scoped-capture-root",
		style=alicorn.layout_style(.Row, width=f32(logical_width), height=f32(logical_height)))
	state.owner = alicorn.container_begin(&ui, .Container, label="native-scoped-capture-owner",
		key="native-scoped-capture-owner", style=alicorn.layout_style(.Column, width=160, height=120))
	_ = alicorn.interaction_scope_register(rt, state.owner, nil,
		alicorn.Interaction_Scope_Options{pointers={.Primary_Down}})
	for {
		event, found := alicorn.interaction_event_next(rt, state.owner)
		if !found { break }
		append(&state.events, event)
		if event.kind == .Pointer && event.pointer.kind == .Down &&
			alicorn.interaction_pointer_capture_begin(rt, state.owner) {
			state.capture_claims += 1
		}
	}
	state.button, state.button_clicked = alicorn.button_ex(&ui, "Overlapped drag source",
		key="native-scoped-capture-button", style=alicorn.layout_style(width=128, height=48))
	identity := alicorn.Semantic_ID{namespace=0x220, value=1}
	_ = alicorn.semantic_bind(&ui, identity)
	_ = alicorn.drag_source(&ui, alicorn.Drag_Type(0x220), identity)
	alicorn.container_end(&ui)
	alicorn.container_end(&ui)
	alicorn.end_frame(&ui)
	return root
}

native_scoped_capture_test_pointer :: proc(data: rawptr, _rt: ^alicorn.Runtime, _event: alicorn.Pointer_Event, _target: alicorn.Node_ID) {
	state := cast(^Native_Scoped_Capture_Test_State)data
	state.legacy_pointer_calls += 1
}

native_scoped_capture_test_drag :: proc(data: rawptr, _rt: ^alicorn.Runtime, _event: alicorn.Drag_Event) {
	state := cast(^Native_Scoped_Capture_Test_State)data
	state.drag_calls += 1
}

native_scoped_capture_test_push_pointer :: proc(t: ^testing.T, kind: sdl3.EventType, x, y: f32, button_down: bool) -> bool {
	event := sdl3.Event{type=kind}
	if kind == .MOUSE_MOTION {
		event.motion.x = x
		event.motion.y = y
		event.motion.state = sdl3.BUTTON_LMASK if button_down else {}
	} else {
		event.button.button = 1
		event.button.clicks = 1
		event.button.down = button_down
		event.button.x = x
		event.button.y = y
	}
	if sdl3.PushEvent(&event) { return true }
	testing.expect(t, false, "SDL should enqueue the synthetic pointer event")
	return false
}

native_scoped_capture_test_pump :: proc(t: ^testing.T, rt: ^alicorn.Runtime, app: ^Application) {
	quit := false
	logical_resize_events, pixel_resize_events, scale_events: int
	text_input_events, composition_events: int
	app_text := ""
	metrics := Window_Metrics{window_logical_height=200}
	pump_events(nil, rt, &metrics, &quit,
		&logical_resize_events, &pixel_resize_events, &scale_events,
		&text_input_events, &composition_events, &app_text, application=app)
	testing.expect(t, !quit, "pointer routing must not request application shutdown")
}

@(test)
test_native_scoped_capture_claims_batched_sdl_sequence_and_cancels_on_focus_loss :: proc(t: ^testing.T) {
	// SDL's event queue is process-global. Serialize this test with the other
	// production-pump fixtures so event initialization and queue draining cannot
	// race with another synthetic host test.
	sync.mutex_lock(&native_sdl_event_test_mutex)
	defer sync.mutex_unlock(&native_sdl_event_test_mutex)
	if !sdl3.InitSubSystem(sdl3.INIT_EVENTS) {
		testing.expect(t, false, "SDL events should initialize for scoped capture routing")
		return
	}
	defer sdl3.QuitSubSystem(sdl3.INIT_EVENTS)
	sdl3.FlushEvents(sdl3.EventType.FIRST, sdl3.EventType.LAST)
	defer sdl3.FlushEvents(sdl3.EventType.FIRST, sdl3.EventType.LAST)

	state := Native_Scoped_Capture_Test_State{}
	defer delete(state.events)
	app := Application{
		state=rawptr(&state),
		build=native_scoped_capture_test_build,
		on_pointer=native_scoped_capture_test_pointer,
		on_drag=native_scoped_capture_test_drag,
	}
	rt := alicorn.new_runtime(alicorn.Rect{0, 0, 320, 200})
	defer alicorn.destroy_runtime(&rt)
	_ = app.build(app.state, &rt, 320, 200, 1)
	button, found := alicorn.node_info(&rt, state.button)
	if !testing.expect(t, found && state.owner != 0, "the host fixture should retain a scoped Button drag source") { return }
	x, y := button.bounds.x+button.bounds.w*0.5, button.bounds.y+button.bounds.h*0.5
	if !native_scoped_capture_test_push_pointer(t, .MOUSE_BUTTON_DOWN, x, y, true) { return }
	if !native_scoped_capture_test_push_pointer(t, .MOUSE_MOTION, x+200, y, true) { return }
	if !native_scoped_capture_test_push_pointer(t, .MOUSE_BUTTON_UP, x+200, y, false) { return }
	native_scoped_capture_test_pump(t, &rt, &app)
	testing.expect(t, alicorn.interaction_pointer_capture_pending(&rt),
		"the SDL event pump should retain the Down claim opportunity until the next description")
	testing.expect(t, state.drag_calls == 0,
		"the built-in drag callback should wait while the scoped component can claim the same batched gesture")
	_ = app.build(app.state, &rt, 320, 200, 1)
	testing.expect(t, state.capture_claims == 1 && !state.button_clicked &&
		alicorn.interaction_pointer_capture_owner(&rt) == 0,
		"claiming after the SDL batch should suppress the built-in Button and consume the buffered terminal Up")
	testing.expect(t, len(state.events) == 3 &&
		state.events[0].pointer.kind == .Down && state.events[1].pointer.kind == .Move &&
		state.events[2].pointer.kind == .Up,
		"the public scope should receive Down, out-of-bounds Move, and Up in original order")
	testing.expect(t, state.drag_calls == 0,
		"claiming the scoped gesture should discard the overlapping native drag lifecycle")

	clear(&state.events)
	if !native_scoped_capture_test_push_pointer(t, .MOUSE_BUTTON_DOWN, x, y, true) { return }
	native_scoped_capture_test_pump(t, &rt, &app)
	_ = app.build(app.state, &rt, 320, 200, 1)
	if !testing.expect(t, alicorn.interaction_pointer_capture_owner(&rt) == state.owner,
		"a Down-only native batch should establish scoped capture") { return }
	clear(&state.events)
	legacy_calls_before_focus_loss := state.legacy_pointer_calls
	focus_lost := sdl3.Event{type=.WINDOW_FOCUS_LOST}
	if !testing.expect(t, sdl3.PushEvent(&focus_lost), "SDL should enqueue focus loss") { return }
	native_scoped_capture_test_pump(t, &rt, &app)
	testing.expect(t, state.legacy_pointer_calls == legacy_calls_before_focus_loss,
		"focus-loss cancellation for a scoped capture must not also reach the legacy application pointer callback")
	_ = app.build(app.state, &rt, 320, 200, 1)
	testing.expect(t, alicorn.interaction_pointer_capture_owner(&rt) == 0 && len(state.events) == 1 &&
		state.events[0].kind == .Pointer && state.events[0].pointer.kind == .Cancel,
		"native focus loss should release capture and deliver one terminal Cancel to the scope")
	_ = app.build(app.state, &rt, 320, 200, 1)
	testing.expect_value(t, len(state.events), 1)
}
