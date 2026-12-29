#+build !js

package sdl3_host

import alicorn "alicorn:runtime"
import host_menus "alicorn:host/menus"
import sdl3_cursor "alicorn:host/sdl3/cursor"
import "core:c"
import "vendor:sdl3"

@(private)
sdl3_webgpu_application_text_owner :: proc(application: ^SDL3_WebGPU_Application) -> alicorn.Node_ID {
	if application == nil || !application.text_input.window_focused { return 0 }
	rt, status := alicorn.hosted_runtime_borrow(&application.hosted)
	if status != .Ok { return 0 }
	return alicorn.application_text_input_owner(rt)
}

@(private)
sdl3_webgpu_application_sync_text_input :: proc(application: ^SDL3_WebGPU_Application) -> bool {
	if application == nil || !application.initialized || application.window == nil { return false }
	state := &application.text_input
	desired := sdl3_webgpu_application_text_owner(application)
	if desired != state.owner {
		if state.composition_owner != 0 {
			_ = alicorn.hosted_runtime_text_input(
				&application.hosted,
				state.composition_owner,
				.Cancel,
			)
			state.composition_owner = 0
		}
		if state.active {
			if !sdl3.ClearComposition(application.window) || !sdl3.StopTextInput(application.window) {
				return false
			}
			state.active = false
		}
		state.owner = 0
		state.last_area_valid = false
		if desired != 0 {
			if !sdl3.StartTextInput(application.window) { return false }
			state.active = true
			state.owner = desired
		}
	}
	if !state.active || state.owner == 0 { return true }
	state.content_inset_top = sdl3_webgpu_application_content_inset(application)
	rt, status := alicorn.hosted_runtime_borrow(&application.hosted)
	if status != .Ok { return false }
	area, valid := alicorn.text_input_area(rt, state.owner)
	if !valid {
		if state.last_area_valid && !sdl3.SetTextInputArea(application.window, nil, 0) { return false }
		state.last_area_valid = false
		state.last_area = {}
		return true
	}
	cached := area
	cached.rect.y += state.content_inset_top
	if state.last_area_valid && state.last_area == cached { return true }
	width := max(1, int(area.rect.w))
	height := max(1, int(area.rect.h))
	rect := sdl3.Rect{
		x=c.int(area.rect.x),
		y=c.int(area.rect.y+state.content_inset_top),
		w=c.int(width),
		h=c.int(height),
	}
	if !sdl3.SetTextInputArea(application.window, &rect, c.int(area.cursor_x)) { return false }
	state.last_area = cached
	state.last_area_valid = true
	return true
}

@(private)
sdl3_webgpu_application_text_composition_active :: proc(
	application: ^SDL3_WebGPU_Application,
	owner: alicorn.Node_ID,
) -> bool {
	if application == nil || owner == 0 { return false }
	if application.text_input.composition_owner == owner { return true }
	rt, status := alicorn.hosted_runtime_borrow(&application.hosted)
	if status != .Ok { return false }
	field, ok := alicorn.text_field_interaction(rt, owner)
	return ok && field.composition_active
}

@(private)
sdl3_webgpu_application_cancel_composition :: proc(
	application: ^SDL3_WebGPU_Application,
	owner: alicorn.Node_ID,
) -> bool {
	if application == nil || owner == 0 { return false }
	status := alicorn.hosted_runtime_text_input(&application.hosted, owner, .Cancel)
	if status != .Ok { return false }
	application.text_input.composition_owner = 0
	return sdl3.ClearComposition(application.window)
}

@(private="file")
SDL3_Key_Route :: struct {
	application: ^SDL3_WebGPU_Application,
	rt: ^alicorn.Runtime,
	event: sdl3.KeyboardEvent,
	owner: alicorn.Node_ID,
}

@(private="file")
sdl3_route_cancel_composition :: proc(data: rawptr) -> alicorn.Key_Route_Result {
	route := cast(^SDL3_Key_Route)data
	if !sdl3_webgpu_application_cancel_composition(route.application, route.owner) { return .Failed }
	return .Handled
}

@(private="file")
sdl3_route_cancel_drag :: proc(data: rawptr) -> alicorn.Key_Route_Result {
	application := (cast(^SDL3_Key_Route)data).application
	if alicorn.hosted_runtime_pointer_cancel(&application.hosted) != .Ok { return .Failed }
	// No pointer event follows the key press to refresh the drag cursor.
	_ = sdl3_cursor.apply(&application.cursor, alicorn.hosted_runtime_pointer_cursor(&application.hosted))
	return .Handled
}

@(private="file")
sdl3_route_menu_navigation :: proc(data: rawptr) -> alicorn.Key_Route_Result {
	route := cast(^SDL3_Key_Route)data
	// Integrated-titlebar menu navigation: bare Alt, Alt+first letter, and
	// menu-mode arrows/Escape precede composition handling, matching the
	// reference host's Windows menu hook.
	if host_menus.native_menu_adapter_handle_keydown(
		&route.application.menu_adapter, int(route.event.key), route.event.mod,
	) {
		return .Handled
	}
	return .Unhandled
}

@(private="file")
sdl3_route_shortcuts :: proc(data: rawptr) -> alicorn.Key_Route_Result {
	route := cast(^SDL3_Key_Route)data
	application, event := route.application, route.event

	// Native menu accelerators are matched before application key routing, in
	// the same order as the SDL_GPU host. A held accelerator is consumed without
	// dispatching a second command.
	if host_menus.menu_service_try_shortcut(
		&application.menu_service,
		route.rt,
		rune(event.key),
		menu_modifiers_from_sdl(event.mod),
		event.repeat,
		host_menus.native_menu_adapter_queue_owner(&application.menu_adapter),
	) {
		return .Handled
	}
	// Host diagnostics sit exactly where native/sdl_gpu places them: after menu
	// accelerators and before application key routing. F10 toggles the
	// performance HUD and is consumed; F11/F12 are host effects that do not
	// consume the key, so the application still receives them.
	if application.diagnostics != nil &&
	   sdl3_diagnostics_key(
		application.diagnostics, event.key, event.mod, event.repeat,
		application.diagnostics_secondary,
	   ) {
		return .Handled
	}
	return .Unhandled
}

@(private="file")
sdl3_route_offer_key :: proc(data: rawptr, event: alicorn.Key_Event) -> alicorn.Key_Route_Result {
	route := cast(^SDL3_Key_Route)data
	handled, status := alicorn.hosted_runtime_key_event(&route.application.hosted, event)
	if status != .Ok { return .Failed }
	return .Handled if handled else .Unhandled
}

@(private="file")
sdl3_route_text_key :: proc(data: rawptr, event: alicorn.Application_Text_Key_Event) -> alicorn.Key_Route_Result {
	route := cast(^SDL3_Key_Route)data
	result, status := alicorn.hosted_runtime_text_key(&route.application.hosted, event)
	if status != .Ok { return .Failed }
	return .Handled if result != .Unhandled else .Unhandled
}

@(private)
sdl3_webgpu_application_key_down :: proc(
	application: ^SDL3_WebGPU_Application,
	event: sdl3.KeyboardEvent,
) -> SDL3_WebGPU_Application_Event_Result {
	if application == nil || !application.initialized { return .Failure }
	rt, status := alicorn.hosted_runtime_borrow(&application.hosted)
	if status != .Ok { return .Failure }
	owner := alicorn.focused_node(rt)
	text_focused := sdl3_webgpu_application_text_owner(application) == owner && owner != 0
	composition_active := sdl3_webgpu_application_text_composition_active(application, owner)

	// Every key-down uses the one Key_Event contract so bindings see keys
	// outside the Application_Key vocabulary.
	key_event := key_event_from_sdl(event, text_focused, composition_active)
	if key, mapped := application_key_from_sdl(event.key, event.mod, text_focused); mapped {
		key_event = key_event_with_application_key(key_event, key)
	}
	text_event, has_text_key := text_key_event_from_sdl(event.key, event.mod)

	// The order lives in runtime/input_routing.odin, shared with the web host
	// and testui.
	route := SDL3_Key_Route{application, rt, event, owner}
	result := alicorn.application_route_key_down(rt, {
		data=&route,
		offer=sdl3_route_offer_key,
		text_key=sdl3_route_text_key,
		cancel_composition=sdl3_route_cancel_composition,
		cancel_drag=sdl3_route_cancel_drag,
		menu_navigation=sdl3_route_menu_navigation,
		shortcuts=sdl3_route_shortcuts,
		keeps_control_tab=true,
	}, {
		key_event=key_event,
		overlay_key=context_menu_key_from_sdl(event.key),
		text_key=text_event,
		has_text_key=has_text_key,
	})
	when ODIN_OS == .Darwin {
		// Matches the reference host: an unhandled non-repeat Escape leaves a
		// fullscreen macOS window before application key routing.
		if result == .Unhandled && event.key == sdl3.K_ESCAPE && !event.repeat {
			if host_menus.native_menu_adapter_exit_fullscreen(&application.menu_adapter) { result = .Handled }
		}
	}
	if result == .Failed || !sdl3_webgpu_application_sync_text_input(application) { return .Failure }
	return .Handled if result == .Handled else .Ignored
}

@(private)
sdl3_webgpu_application_text_input :: proc(
	application: ^SDL3_WebGPU_Application,
	event: sdl3.TextInputEvent,
) -> SDL3_WebGPU_Application_Event_Result {
	if event.text == nil || !application.text_input.active || application.text_input.owner == 0 { return .Ignored }
	text := string(event.text)
	_ = alicorn.hosted_runtime_binding_cancel(&application.hosted)
	input_status := alicorn.hosted_runtime_text_input(
		&application.hosted,
		application.text_input.owner,
		.Commit,
		text,
	)
	if input_status != .Ok { return .Ignored }
	application.text_input.composition_owner = 0
	if !sdl3_webgpu_application_sync_text_input(application) { return .Failure }
	return .Handled
}

@(private)
sdl3_webgpu_application_text_editing :: proc(
	application: ^SDL3_WebGPU_Application,
	event: sdl3.TextEditingEvent,
) -> SDL3_WebGPU_Application_Event_Result {
	if !application.text_input.active || application.text_input.owner == 0 { return .Ignored }
	_ = alicorn.hosted_runtime_binding_cancel(&application.hosted)
	text := ""
	if event.text != nil { text = string(event.text) }
	kind := alicorn.Hosted_Text_Input_Kind.Preedit
	if len(text) == 0 { kind = .Cancel }
	selection_start := max(0, int(event.start))
	selection_length := max(0, int(event.length))
	input_status := alicorn.hosted_runtime_text_input(
		&application.hosted,
		application.text_input.owner,
		kind,
		text,
		selection_start,
		selection_length,
	)
	if input_status != .Ok { return .Ignored }
	if kind == .Preedit { application.text_input.composition_owner = application.text_input.owner }
	else { application.text_input.composition_owner = 0 }
	if !sdl3_webgpu_application_sync_text_input(application) { return .Failure }
	return .Handled
}
