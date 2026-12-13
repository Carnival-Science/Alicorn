package alicorn_sdl_gpu

import "core:sync"
import "core:testing"
import alicorn "../../runtime"
import host_bindings "alicorn:host/bindings"
import "vendor:sdl3"

Native_Binding_Test_App :: struct {
	commands:      [4]alicorn.Action_ID,
	command_count: int,
}

native_binding_test_command :: proc(state: rawptr, rt: ^alicorn.Runtime, command: alicorn.Action_ID) {
	app := cast(^Native_Binding_Test_App)state
	if app != nil && app.command_count < len(app.commands) {
		app.commands[app.command_count] = command
		app.command_count += 1
	}
}

@(test)
test_native_binding_dispatch_uses_native_command_cause_and_enabled_gate :: proc(t: ^testing.T) {
	runtime: alicorn.Runtime
	runtime = alicorn.new_runtime(alicorn.Rect{0, 0, 320, 200})
	defer alicorn.destroy_runtime(&runtime)
	app: Native_Binding_Test_App
	application := Application{
		state=rawptr(&app),
		on_command=native_binding_test_command,
	}
	ok := native_binding_dispatch(rawptr(&application), &runtime, alicorn.Action_ID(77))
	testing.expect(t, ok)
	testing.expect_value(t, app.command_count, 1)
	testing.expect_value(t, app.commands[0], alicorn.Action_ID(77))
	testing.expect(t, runtime.invalidated,
		"a native binding dispatch invalidates the application description")

	// A disabled borrowed menu item blocks the same command through the shared
	// enabled gate, matching native menu accelerators.
	items := [?]alicorn.Menu_Item{
		{
			kind=.Command,
			command=alicorn.Action_ID(78),
			label="Disabled",
			state=alicorn.Action_State{enabled=false},
		},
	}
	menus := [?]alicorn.Menu{{label="Edit", items=items[:]}}
	application.menus = menus[:]
	ok = native_binding_dispatch(rawptr(&application), &runtime, alicorn.Action_ID(78))
	testing.expect(t, !ok)
	testing.expect_value(t, app.command_count, 1)
}

Native_Rebind_Batch_Test_App :: struct {
	commands:      [4]alicorn.Action_ID,
	command_count: int,
	// on_wake remaps in place and asks for a rebind when request is set.
	bindings:      []alicorn.Command_Binding,
	request:       Application_Rebind_Request,
	remap_on_wake: bool,
	wakes:         int,
}

native_rebind_batch_test_command :: proc(state: rawptr, rt: ^alicorn.Runtime, command: alicorn.Action_ID) {
	app := cast(^Native_Rebind_Batch_Test_App)state
	if app.command_count < len(app.commands) {
		app.commands[app.command_count] = command
		app.command_count += 1
	}
}

native_rebind_batch_test_wake :: proc(state: rawptr, rt: ^alicorn.Runtime) {
	app := cast(^Native_Rebind_Batch_Test_App)state
	app.wakes += 1
	if !app.remap_on_wake { return }
	// Remap an unrelated binding in place, then call the host's rebind point.
	app.bindings[1].strokes[0][0] = alicorn.Binding_Key{key=.H, modifiers={.Primary}}
	application_request_rebind(app.request)
}

// The platform's Primary modifier: Command on macOS, Ctrl elsewhere.
NATIVE_REBIND_BATCH_TEST_PRIMARY :: sdl3.KMOD_GUI when ODIN_OS == .Darwin else sdl3.KMOD_CTRL

native_rebind_batch_test_key :: proc(key: sdl3.Keycode, scancode: sdl3.Scancode) -> sdl3.Event {
	event := sdl3.Event{}
	event.key = sdl3.KeyboardEvent{
		type=.KEY_DOWN,
		key=key,
		scancode=scancode,
		mod=NATIVE_REBIND_BATCH_TEST_PRIMARY,
		down=true,
	}
	return event
}

// Runs one event batch: Ctrl+K arms the chord, an application wake event is
// delivered between the two strokes, then Ctrl+S would complete the chord. All
// three are drained by a single pump_events call, as in the real host loop.
native_rebind_batch_test_run :: proc(
	t: ^testing.T,
	app: ^Native_Rebind_Batch_Test_App,
	rebind: ^Native_Rebind_State,
	remap_on_wake: bool,
) {
	chord := [][]alicorn.Binding_Key{{
		alicorn.Binding_Key{key=.K, modifiers={.Primary}},
		alicorn.Binding_Key{key=.S, modifiers={.Primary}},
	}}
	other := [][]alicorn.Binding_Key{{alicorn.Binding_Key{key=.J, modifiers={.Primary}}}}
	bindings := []alicorn.Command_Binding{
		{command=alicorn.Action_ID(120), strokes=chord, scope="Global"},
		{command=alicorn.Action_ID(121), strokes=other, scope="Global"},
	}
	application := Application{
		state=rawptr(app),
		bindings=alicorn.Binding_Table{bindings=bindings},
		on_command=native_rebind_batch_test_command,
		on_wake=native_rebind_batch_test_wake,
	}
	service: host_bindings.Binding_Service
	host_bindings.binding_service_init(&service, application.bindings, rawptr(&application), native_binding_dispatch)
	// The resolver, application and binding table are locals of this run. The
	// deferred clear removes them from the caller's records on every exit, so the
	// explicit conversions below are safe.
	defer {
		rebind.bindings = nil
		rebind.application = nil
		app.bindings = nil
	}
	rebind^ = Native_Rebind_State{
		bindings=cast(^host_bindings.Binding_Service)rawptr(&service),
		application=cast(^Application)rawptr(&application),
	}
	app.bindings = (cast([^]alicorn.Command_Binding)rawptr(raw_data(bindings)))[:len(bindings)]
	app.request = Application_Rebind_Request{data=rawptr(rebind), request=native_application_request_rebind}
	app.remap_on_wake = remap_on_wake

	wake_id := sdl3.RegisterEvents(1)
	if wake_id == 0 { testing.expect(t, false, "SDL should register an application wake event"); return }
	wake_event := sdl3.EventType(wake_id)
	events := [3]sdl3.Event{
		native_rebind_batch_test_key(sdl3.K_K, .K),
		sdl3.Event{type=wake_event},
		native_rebind_batch_test_key(sdl3.K_S, .S),
	}
	for &event in events {
		if !sdl3.PushEvent(&event) { testing.expect(t, false, "SDL should enqueue the batch"); return }
	}
	rt := alicorn.new_runtime(alicorn.Rect{0, 0, 320, 200})
	defer alicorn.destroy_runtime(&rt)
	quit := false
	logical_resize_events, pixel_resize_events, scale_events: int
	text_input_events, composition_events: int
	platform_text := ""
	metrics := Window_Metrics{}
	pump_events(
		nil, &rt, &metrics, &quit,
		&logical_resize_events, &pixel_resize_events, &scale_events,
		&text_input_events, &composition_events, &platform_text,
		application=&application,
		wake_event=wake_event,
		wake_event_enabled=true,
		bindings=&service,
	)
	testing.expect_value(t, app.wakes, 1)
}

@(test)
test_native_rebind_cancels_pending_chord_within_one_event_batch :: proc(t: ^testing.T) {
	sync.mutex_lock(&native_sdl_event_test_mutex)
	defer sync.mutex_unlock(&native_sdl_event_test_mutex)
	if !sdl3.Init(sdl3.INIT_EVENTS) { testing.expect(t, false, "SDL events should initialize"); return }
	defer sdl3.Quit()

	// Control: without a rebind the batch completes the chord, so the fixture
	// really exercises a pending chord across the wake event.
	control: Native_Rebind_Batch_Test_App
	control_rebind: Native_Rebind_State
	native_rebind_batch_test_run(t, &control, &control_rebind, false)
	testing.expect_value(t, control.command_count, 1)
	testing.expect_value(t, control.commands[0], alicorn.Action_ID(120))
	testing.expect(t, !control_rebind.menu_refresh_pending)

	// A rebind requested by the wake callback must cancel the chord before the
	// next key transition in the same pump, not after the pump returns.
	app: Native_Rebind_Batch_Test_App
	rebind: Native_Rebind_State
	native_rebind_batch_test_run(t, &app, &rebind, true)
	testing.expect_value(t, app.command_count, 0)
	testing.expect(t, rebind.menu_refresh_pending,
		"the native menu refresh stays deferred to the pre-wait boundary")
	testing.expect(t, native_application_apply_rebind(&rebind))
	testing.expect(t, !native_application_apply_rebind(&rebind), "the refresh is consumed once")
}

@(test)
test_native_secondary_rebind_is_applied_before_idle_wait :: proc(t: ^testing.T) {
	manager := Native_Secondary_Window_Manager{}
	child := new(Native_Secondary_Window)
	defer free(child)
	child.active = true
	child.rebind = Native_Rebind_State{application=&child.application, menu=&child.native_menu}
	manager.child = child
	primary := Native_Rebind_State{}

	testing.expect_value(t, native_application_apply_rebinds_before_wait(&primary, &manager), 0)
	// A secondary-window callback (menu command, dialog, scheduled wake, tick,
	// or description) asks for a rebind after the child's own safe point.
	application_request_rebind(Application_Rebind_Request{data=rawptr(&child.rebind), request=native_application_request_rebind})
	testing.expect(t, child.rebind.menu_refresh_pending)
	testing.expect_value(t, native_application_apply_rebinds_before_wait(&primary, &manager), 1)
	testing.expect(t, !child.rebind.menu_refresh_pending)
	// Consumed requests leave nothing behind, so the host returns to true idle.
	testing.expect_value(t, native_application_apply_rebinds_before_wait(&primary, &manager), 0)
	manager.child = nil
}
