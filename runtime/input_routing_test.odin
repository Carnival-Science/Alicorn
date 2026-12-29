#+build !js
package alicorn

import "core:testing"

// Native top-level menu navigation (Windows Alt navigation) precedes
// composition cancellation and accelerator routing, matching the reference
// host's event-dispatch order.

Key_Route_Probe :: struct {
	menu_calls, cancel_calls, shortcut_calls: int,
	menu_handles:                             bool,
}

key_route_test_menu :: proc(data: rawptr) -> Key_Route_Result {
	probe := cast(^Key_Route_Probe)data
	probe.menu_calls += 1
	return .Handled if probe.menu_handles else .Unhandled
}

key_route_test_cancel :: proc(data: rawptr) -> Key_Route_Result {
	probe := cast(^Key_Route_Probe)data
	probe.cancel_calls += 1
	return .Handled
}

key_route_test_shortcuts :: proc(data: rawptr) -> Key_Route_Result {
	probe := cast(^Key_Route_Probe)data
	probe.shortcut_calls += 1
	return .Handled
}

@(test)
test_application_key_route_runs_menu_navigation_before_composition :: proc(t: ^testing.T) {
	rt := new_runtime(Rect{0, 0, 200, 100})
	defer destroy_runtime(&rt)
	probe := Key_Route_Probe{menu_handles=true}
	host := Application_Key_Route_Host{
		data=rawptr(&probe),
		menu_navigation=key_route_test_menu,
		cancel_composition=key_route_test_cancel,
		shortcuts=key_route_test_shortcuts,
	}
	input := Application_Key_Down{
		key_event=Key_Event{key=.Escape, composition_active=true},
	}
	result := application_route_key_down(&rt, host, input)
	testing.expect(t, result == .Handled && probe.menu_calls == 1 &&
		probe.cancel_calls == 0 && probe.shortcut_calls == 0,
		"menu navigation consumes the key before composing Escape cancellation")
	probe = Key_Route_Probe{menu_handles=false}
	input.key_event.composition_active = false
	result = application_route_key_down(&rt, host, input)
	testing.expect(t, result == .Handled && probe.menu_calls == 1 &&
		probe.cancel_calls == 0 && probe.shortcut_calls == 1,
		"when menu navigation declines, escape and shortcut routing continue in order")
}
