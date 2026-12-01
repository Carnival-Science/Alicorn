package plugin_host

import "core:testing"
import alicorn "alicorn:runtime"
import win "core:sys/windows"

@(test)
test_plugin_parent_validation_is_typed :: proc(t: ^testing.T) {
	when ODIN_OS == .Windows {
		parent := Plugin_Native_Parent{kind=.Windows_HWND}
		testing.expect_value(t, plugin_status_for_parent(parent), Plugin_Status.Invalid_Argument)
		cocoa := Plugin_Native_Parent{kind=.Cocoa_NSView, window=rawptr(uintptr(1))}
		testing.expect_value(t, plugin_status_for_parent(cocoa), Plugin_Status.Unsupported_Parent)
		wayland := Plugin_Native_Parent{kind=.Wayland_Surface, window=rawptr(uintptr(1))}
		testing.expect_value(t, plugin_status_for_parent(wayland), Plugin_Status.Unsupported_Parent)
	} else {
		wayland := Plugin_Native_Parent{kind=.Wayland_Surface, window=rawptr(uintptr(1))}
		testing.expect_value(t, plugin_status_for_parent(wayland), Plugin_Status.Unsupported_Wayland)
		x11 := Plugin_Native_Parent{kind=.X11_Window, window=rawptr(uintptr(1))}
		testing.expect_value(t, plugin_status_for_parent(x11), Plugin_Status.Unsupported_Platform)
	}
}

@(test)
test_plugin_capabilities_report_the_platform_contract :: proc(t: ^testing.T) {
	caps := plugin_capabilities()
	when ODIN_OS == .Windows {
		testing.expect(t, caps.embedded_surface && caps.surface_from_hwnd && caps.child_window,
			"Windows Phase B should advertise an embedded HWND surface")
		testing.expect(t, caps.scoped_input && caps.device_recovery,
			"Windows Phase B should advertise scoped input and device recovery")
		testing.expect(t, !caps.floating_fallback_only,
			"Windows should not force a floating fallback")
	} else {
		testing.expect(t, caps.floating_fallback_only,
			"non-Windows Phase B should force a floating fallback")
	}
}

@(test)
test_plugin_host_config_defaults_are_explicit :: proc(t: ^testing.T) {
	config := plugin_host_config_clear()
	testing.expect_value(t, config.power_preference, Plugin_Power_Preference.High_Performance)
	testing.expect(t, config.debug_device_label != "", "device label should be non-empty for attribution")
	editor := plugin_editor_config_clear()
	testing.expect_value(t, editor.dpi_scale, f32(1))
	testing.expect_value(t, editor.visible, true)
	testing.expect_value(t, editor.clear_color, PLUGIN_DEFAULT_CLEAR_COLOR)
}

@(test)
test_plugin_status_strings_name_the_floating_fallback :: proc(t: ^testing.T) {
	testing.expect(t, plugin_status_string(.Unsupported_Wayland) != "",
		"Wayland refusal should have a message")
	testing.expect(t, plugin_status_string(.Unsupported_Platform) != "",
		"unsupported platform should have a message")
}

when ODIN_OS == .Windows {
	@(test)
	test_plugin_win32_key_translation_covers_bindings_and_text :: proc(t: ^testing.T) {
		testing.expect_value(t, plugin_key_spec_from_vk(u32(win.VK_A)), alicorn.Key_Spec.A)
		testing.expect_value(t, plugin_key_spec_from_vk(u32(win.VK_5)), alicorn.Key_Spec.Five)
		testing.expect_value(t, plugin_key_spec_from_vk(u32(win.VK_F12)), alicorn.Key_Spec.F12)
		testing.expect_value(t, plugin_key_spec_from_vk(u32(win.VK_LEFT)), alicorn.Key_Spec.Left)
		testing.expect_value(t, plugin_key_spec_from_vk(u32(win.VK_OEM_MINUS)), alicorn.Key_Spec.Minus)
		testing.expect_value(t, plugin_key_spec_from_vk(0x1234), alicorn.Key_Spec.Unknown)
	}

	@(test)
	test_plugin_win32_application_keys_match_platform_conventions :: proc(t: ^testing.T) {
		key, ok := plugin_application_key_from_vk(u32(win.VK_UP), {})
		testing.expect(t, ok && key == .Up, "Up should map to the application vocabulary")
		key, ok = plugin_application_key_from_vk(u32(win.VK_F), {control=true})
		testing.expect(t, ok && key == .Find, "Ctrl+F should map to Find")
		_, ok = plugin_application_key_from_vk(u32(win.VK_F), {shift=true})
		testing.expect(t, !ok, "bare F should not become Find")
	}

	@(test)
	test_plugin_win32_text_keys_are_host_normalized :: proc(t: ^testing.T) {
		key, ok := plugin_text_key_from_vk(u32(win.VK_LEFT), {control=true})
		testing.expect(t, ok && key == .Word_Left, "Ctrl+Left should be a word-left intent")
		key, ok = plugin_text_key_from_vk(u32(win.VK_BACK), {control=true})
		testing.expect(t, ok && key == .Delete_Word_Backward, "Ctrl+Backspace should delete a word")
		key, ok = plugin_text_key_from_vk(u32(win.VK_TAB), {})
		testing.expect(t, ok && key == .Tab, "Tab is an editing intent for a text owner")
	}
}

Plugin_Accessibility_Test_State :: struct {
	syncs, drains, focus_changes, destroys: int,
}

plugin_accessibility_test_sync :: proc(data: rawptr, rt: ^alicorn.Runtime, content_inset_top, scale_x, scale_y: f32) {
	(cast(^Plugin_Accessibility_Test_State)data).syncs += 1
}

plugin_accessibility_test_drain :: proc(data: rawptr, hosted: ^alicorn.Hosted_Runtime) {
	(cast(^Plugin_Accessibility_Test_State)data).drains += 1
}

plugin_accessibility_test_focus :: proc(data: rawptr, focused: bool) {
	(cast(^Plugin_Accessibility_Test_State)data).focus_changes += 1
}

plugin_accessibility_test_destroy :: proc(data: rawptr) {
	(cast(^Plugin_Accessibility_Test_State)data).destroys += 1
}

plugin_accessibility_test_attach :: proc(data: rawptr, kind: Plugin_Parent_Kind, native_window: rawptr) -> bool {
	return true
}

@(test)
test_plugin_accessibility_callbacks_other_than_attach_are_optional :: proc(t: ^testing.T) {
	state: Plugin_Accessibility_Test_State
	// A custom adapter that supplies only attach must not crash the host on
	// its first step, focus change, or teardown.
	partial := Plugin_Accessibility{data=rawptr(&state), attach=plugin_accessibility_test_attach}
	plugin_accessibility_sync(partial, nil, 0, 1, 1)
	plugin_accessibility_drain(partial, nil)
	plugin_accessibility_focus_changed(partial, true)
	plugin_accessibility_destroy(partial)
	testing.expect_value(t, state, Plugin_Accessibility_Test_State{})

	full := Plugin_Accessibility{
		data=rawptr(&state),
		attach=plugin_accessibility_test_attach,
		sync=plugin_accessibility_test_sync,
		drain=plugin_accessibility_test_drain,
		focus_changed=plugin_accessibility_test_focus,
		destroy=plugin_accessibility_test_destroy,
	}
	plugin_accessibility_sync(full, nil, 0, 1, 1)
	plugin_accessibility_drain(full, nil)
	plugin_accessibility_focus_changed(full, false)
	plugin_accessibility_destroy(full)
	testing.expect_value(t, state, Plugin_Accessibility_Test_State{1, 1, 1, 1})
}

when ODIN_OS == .Windows {
	Plugin_Wait_Test_State :: struct {
		request:         ^Plugin_GPU_Request,
		pumps:           int,
		complete_on_pump: int,
	}

	plugin_wait_test_clock: u64

	plugin_wait_test_now :: proc() -> u64 { return plugin_wait_test_clock }

	plugin_wait_test_pump :: proc(data: rawptr) {
		state := cast(^Plugin_Wait_Test_State)data
		state.pumps += 1
		// Every pump also advances the clock past the deadline, so the only way
		// to report success is to look at completion before the deadline.
		plugin_wait_test_clock += 1_000
		if state.pumps == state.complete_on_pump { state.request.complete = true }
	}

	@(test)
	test_plugin_device_wait_prefers_completion_over_expired_deadline :: proc(t: ^testing.T) {
		request: Plugin_GPU_Request
		state := Plugin_Wait_Test_State{request=&request, complete_on_pump=1}
		plugin_wait_test_clock = 0
		testing.expect(t, plugin_wait_request(&request, 500, plugin_wait_test_pump, rawptr(&state),
			plugin_wait_test_now, 0), "a request completed by the final pump is not a timeout")
		testing.expect_value(t, state.pumps, 1)

		pending: Plugin_GPU_Request
		state = Plugin_Wait_Test_State{request=&pending}
		plugin_wait_test_clock = 0
		testing.expect(t, !plugin_wait_request(&pending, 2_500, plugin_wait_test_pump, rawptr(&state),
			plugin_wait_test_now, 0), "an incomplete request times out")
		testing.expect_value(t, state.pumps, 3)

		state = Plugin_Wait_Test_State{request=&request}
		testing.expect(t, plugin_wait_request(&request, 0, plugin_wait_test_pump, rawptr(&state),
			plugin_wait_test_now, 0), "an already completed request returns without pumping")
		testing.expect_value(t, state.pumps, 0)
	}

	@(test)
	test_plugin_abandoned_request_outlives_the_waiter :: proc(t: ^testing.T) {
		impl: Plugin_Host_Impl
		defer delete(impl.abandoned_requests)
		request := new(Plugin_GPU_Request)
		plugin_abandon_request(&impl, request)
		testing.expect(t, request.abandoned)
		testing.expect_value(t, len(impl.abandoned_requests), 1)
		// A late callback writes into host-owned storage, not a dead stack frame.
		plugin_device_callback(.Success, nil, {}, rawptr(request), nil)
		plugin_adapter_callback(.Success, nil, {}, rawptr(request), nil)
		testing.expect(t, request.complete && request.device == nil && request.adapter == nil)
		plugin_free_abandoned_requests(&impl)
		testing.expect_value(t, len(impl.abandoned_requests), 0)
	}
}

when ODIN_OS == .Windows {
	@(test)
	test_plugin_device_loss_callbacks_are_scoped_to_the_installed_generation :: proc(t: ^testing.T) {
		impl: Plugin_Host_Impl
		defer delete(impl.abandoned_requests)
		host := Plugin_Host{impl=&impl}
		generation_token :: proc(generation: u64) -> rawptr { return rawptr(uintptr(generation)) }

		// Attempt 1 times out: its request is abandoned and generation 1 never
		// becomes installed.
		impl.device_generation = 1
		abandoned := new(Plugin_GPU_Request)
		plugin_abandon_request(&impl, abandoned)
		// Its late completion is absorbed without touching the host...
		plugin_device_callback(.Success, nil, {}, rawptr(abandoned), nil)
		testing.expect(t, abandoned.complete && abandoned.device == nil)
		// ...and so is the loss callback of the device it delivered.
		plugin_device_lost_callback(nil, .Destroyed, {}, rawptr(&host), generation_token(1))
		testing.expect(t, !impl.device_lost, "an abandoned device must not mark the host lost")

		// Attempt 2 succeeds and installs generation 2.
		impl.device_generation = 2
		impl.installed_generation = 2
		plugin_device_lost_callback(nil, .Destroyed, {}, rawptr(&host), generation_token(1))
		testing.expect(t, !impl.device_lost, "an obsolete generation must not invalidate the replacement device")
		plugin_device_lost_callback(nil, .Unknown, {}, rawptr(&host), nil)
		testing.expect(t, !impl.device_lost, "an untagged callback is ignored")
		plugin_device_lost_callback(nil, .Unknown, {}, rawptr(&host), generation_token(2))
		testing.expect(t, impl.device_lost && impl.device_loss_reason == .Unknown,
			"the installed device's loss is still reported")

		// Teardown retires the generation before release, so the drop-time
		// callback is not mistaken for a loss.
		impl.device_lost = false
		impl.installed_generation = 0
		plugin_device_lost_callback(nil, .Destroyed, {}, rawptr(&host), generation_token(2))
		testing.expect(t, !impl.device_lost, "an intentional release is not a device loss")
		plugin_free_abandoned_requests(&impl)
		testing.expect_value(t, len(impl.abandoned_requests), 0)
	}
}

when ODIN_OS == .Windows {
	@(test)
	test_plugin_device_loss_during_installation_rejects_the_device :: proc(t: ^testing.T) {
		impl: Plugin_Host_Impl
		host := Plugin_Host{impl=&impl}
		token :: proc(generation: u64) -> rawptr { return rawptr(uintptr(generation)) }

		// Generation 3 is in flight: wgpu is creating the device.
		impl.device_generation = 3
		impl.installing_generation = 3
		plugin_device_lost_callback(nil, .Unknown, {}, rawptr(&host), token(3))
		testing.expect(t, impl.installation_lost && impl.device_loss_reason == .Unknown,
			"a loss before installation is recorded against the installing device")
		testing.expect(t, !impl.device_lost && impl.device_losses == 0,
			"an installing device's loss is not reported as a loss of the installed device")

		// The waiter rejects that device and retires the installing generation, so
		// the drop-time callback from releasing it is inert.
		impl.installing_generation = 0
		impl.installation_lost = false
		plugin_device_lost_callback(nil, .Destroyed, {}, rawptr(&host), token(3))
		testing.expect(t, !impl.installation_lost && !impl.device_lost)

		// Generation 4 installs; a loss right after installation (for example
		// while recovery reattaches presenters) is counted, so recovery cannot
		// clear it when it completes.
		impl.device_generation = 4
		impl.installed_generation = 4
		losses_before := impl.device_losses
		plugin_device_lost_callback(nil, .Unknown, {}, rawptr(&host), token(4))
		testing.expect(t, impl.device_lost && impl.device_losses == losses_before+1,
			"a loss after installation must survive the installer's completion")
	}
}
