#+build js wasm32, js wasm64p32

package web_host

// Input for the mirrored control tree. A control there can hold DOM focus, so
// assistive technology can follow the keyboard. The runtime stays the only
// editor: keys take the same route as on the canvas, and text the browser would
// insert is handed to the runtime instead. Only edits a page cannot intercept,
// such as an input method's or an assistive technology's, reach the DOM first and
// are then adopted.

import alicorn "alicorn:runtime"
import "core:fmt"
import "core:sys/wasm/js"

@(private="file")
MIRROR_EVENTS := [?]struct{name: string, callback: proc(js.Event)}{
	{"beforeinput", browser_mirror_before_input},
	{"compositionstart", browser_mirror_composition_start},
	{"compositionupdate", browser_mirror_composition_update},
	{"compositionend", browser_mirror_composition_end},
	{"focusin", browser_mirror_focus_in},
	{"focusout", browser_mirror_focus_out},
}

browser_input_attach_accessibility :: proc(input: ^Browser_Input, accessibility: ^Browser_Accessibility) -> bool {
	if input == nil || !input.attached || accessibility == nil || !accessibility.initialized { return false }
	input.accessibility = accessibility
	accessibility.input = input
	if !js.add_event_listener(accessibility.root_id, .Key_Down, rawptr(input), browser_mirror_key_down, use_capture=true) {
		browser_input_detach_accessibility(input)
		return false
	}
	for event in MIRROR_EVENTS {
		if !js.add_custom_event_listener(accessibility.root_id, event.name, rawptr(input), event.callback, use_capture=true) {
			browser_input_detach_accessibility(input)
			return false
		}
	}
	return true
}

browser_input_detach_accessibility :: proc(input: ^Browser_Input) {
	if input == nil || input.accessibility == nil { return }
	root := input.accessibility.root_id
	_ = js.remove_event_listener(root, .Key_Down, rawptr(input), browser_mirror_key_down, use_capture=true)
	for event in MIRROR_EVENTS {
		_ = js.remove_custom_event_listener(root, event.name, rawptr(input), event.callback, use_capture=true)
	}
	input.accessibility.input = nil
	input.accessibility = nil
	input.mirror_active = false
}

@(private="file")
browser_mirror_root_key :: proc(input: ^Browser_Input, key: string) -> string {
	return browser_accessibility_dom_key_string(input.accessibility.root_id, key)
}

// browser_mirror_control_focused reports whether the runtime's focus is on the
// control that received the event, moving it there first when it can.
@(private="file")
browser_mirror_control_focused :: proc(input: ^Browser_Input) -> bool {
	scratch := browser_scratch_make()
	if scratch.arena == nil { return false }
	previous_temp := context.temp_allocator
	context.temp_allocator = scratch.allocator
	defer {
		context.temp_allocator = previous_temp
		browser_scratch_destroy(&scratch)
	}
	target := browser_mirror_root_key(input, "alicornTarget")
	if target == input.accessibility.root_id { return true }
	if browser_accessibility_current_dom_id(input.accessibility) == target { return true }
	for _, binding in input.accessibility.bindings {
		if binding.dom_id != target { continue }
		return alicorn.semantic_actions_has(binding.actions, .Focus) &&
			browser_accessibility_request(binding, .Focus) &&
			browser_accessibility_current_dom_id(input.accessibility) == target
	}
	return false
}

@(private="file")
browser_mirror_key_down :: proc(event: js.Event) {
	input := cast(^Browser_Input)event.user_data
	if input == nil || input.host == nil || input.accessibility == nil { return }
	scratch := browser_scratch_make()
	if scratch.arena == nil { return }
	previous_temp := context.temp_allocator
	context.temp_allocator = scratch.allocator
	defer {
		context.temp_allocator = previous_temp
		browser_scratch_destroy(&scratch)
	}
	if browser_mirror_root_key(input, "alicornClaimed") != "" { return }
	input.mirror_active = true
	if !browser_input_route_key(input, event, browser_mirror_control_focused(input)) { return }
	// The runtime has acted, so neither the browser's default nor a listener on
	// the control itself may act again.
	js.event_prevent_default()
	js.event_stop_propagation()
	browser_input_sync_focus_target(input)
	input.wake(input.wake_data)
}

@(private="file")
browser_mirror_text_owner :: proc(input: ^Browser_Input) -> (single_line, ok: bool) {
	rt, status := alicorn.hosted_runtime_borrow(input.host)
	if status != .Ok { return }
	info, found := alicorn.node_info(rt, alicorn.focused_node(rt))
	if !found || !info.active || info.disabled { return }
	return info.kind == .Text_Field, info.kind == .Text_Field || info.text_input_target
}

@(private="file")
browser_mirror_text_key :: proc(input: ^Browser_Input, key: alicorn.Application_Text_Navigation_Key) {
	_, _ = alicorn.hosted_runtime_text_key(input.host, alicorn.Application_Text_Key_Event{key=key})
}

@(private="file")
browser_mirror_before_input :: proc(event: js.Event) {
	input := cast(^Browser_Input)event.user_data
	if input == nil || input.host == nil || input.accessibility == nil { return }
	scratch := browser_scratch_make()
	if scratch.arena == nil { return }
	previous_temp := context.temp_allocator
	context.temp_allocator = scratch.allocator
	defer {
		context.temp_allocator = previous_temp
		browser_scratch_destroy(&scratch)
	}
	if event.is_composing || input.composition_active || .Cancelable not_in event.options ||
	   browser_mirror_root_key(input, "alicornClaimed") != "" { return }
	if !browser_mirror_control_focused(input) { return }
	if _, ok := browser_mirror_text_owner(input); !ok { return }
	kind := browser_mirror_root_key(input, "alicornInputType")
	action := web_input_edit(kind)
	if action.kind == .Native { return }
	js.event_prevent_default()
	data := browser_mirror_root_key(input, "alicornInputData")
	switch action.kind {
	case .Insert:
		if len(data) > 0 { _ = browser_input_send_text(input, .Commit, data) }
	case .Insert_Line:
		_ = browser_input_send_text(input, .Commit, "\n")
	case .Paste:
		if len(data) > 0 { _ = alicorn.hosted_runtime_text_paste(input.host, data) }
	case .Key:
		browser_mirror_text_key(input, action.key)
	case .Native:
	}
	input.wake(input.wake_data)
}

// browser_mirror_adopt_edit applies an edit the browser has already made to a
// built-in text field, as one replacement through the ordinary editing path. The
// application can still refuse or change it, so the field is written back.
browser_mirror_adopt_edit :: proc(input: ^Browser_Input, binding: ^Browser_Accessibility_Binding, value: string, timestamp: f64) {
	binding.accessibility.force_sync = true
	defer input.wake(input.wake_data)
	// Some browsers repeat a finished composition as an ordinary edit.
	if input.composition_active { return }
	if input.suppress_composition_echo {
		input.suppress_composition_echo = false
		elapsed := timestamp - input.last_composition_timestamp
		if elapsed >= 0 && elapsed <= 0.05 { return }
	}
	rt, status := alicorn.hosted_runtime_borrow(input.host)
	if status != .Ok { return }
	node, found := alicorn.semantic_node_lookup(rt, binding.id)
	if !found || (alicorn.focused_node(rt) != node.visual_node && !browser_accessibility_request(binding, .Focus)) { return }
	start, end, replacement := browser_accessibility_text_edit(binding.value, value)
	if !alicorn.set_text_selection(rt, node.visual_node, start, end) { return }
	if len(replacement) > 0 {
		_ = browser_input_send_text(input, .Commit, replacement)
	} else if end > start {
		browser_mirror_text_key(input, .Delete)
	}
}

@(private="file")
browser_mirror_composition_start :: proc(event: js.Event) {
	input := cast(^Browser_Input)event.user_data
	if input == nil || input.accessibility == nil || !browser_mirror_control_focused(input) { return }
	if _, ok := browser_mirror_text_owner(input); !ok { return }
	// browser_mirror_control_focused owns its own scratch arena; this scope has
	// no further temporary allocations.
	if input.composition_active { browser_input_cancel_composition(input) }
	input.suppress_composition_echo = false
	input.composition_active = true
	input.composition_cancel_on_end = false
}

@(private="file")
browser_mirror_composition_update :: proc(event: js.Event) {
	input := cast(^Browser_Input)event.user_data
	if input == nil || input.accessibility == nil || !input.composition_active { return }
	scratch := browser_scratch_make()
	if scratch.arena == nil { return }
	previous_temp := context.temp_allocator
	context.temp_allocator = scratch.allocator
	defer {
		context.temp_allocator = previous_temp
		browser_scratch_destroy(&scratch)
	}
	data := browser_mirror_root_key(input, "alicornInputData")
	caret := browser_utf16_offset_to_character_index(data, max(int))
	_ = browser_input_send_text(input, .Preedit, data, caret, caret)
}

@(private="file")
browser_mirror_composition_end :: proc(event: js.Event) {
	input := cast(^Browser_Input)event.user_data
	if input == nil || input.accessibility == nil || !input.composition_active { return }
	scratch := browser_scratch_make()
	if scratch.arena == nil { return }
	previous_temp := context.temp_allocator
	context.temp_allocator = scratch.allocator
	defer {
		context.temp_allocator = previous_temp
		browser_scratch_destroy(&scratch)
	}
	data := browser_mirror_root_key(input, "alicornInputData")
	if input.composition_cancel_on_end || len(data) == 0 {
		_ = browser_input_send_text(input, .Cancel)
	} else if browser_input_send_text(input, .Commit, data) {
		input.suppress_composition_echo = true
		input.last_composition_timestamp = event.timestamp
	}
	input.composition_active = false
	input.composition_cancel_on_end = false
	input.accessibility.force_sync = true
	input.wake(input.wake_data)
}

@(private="file")
browser_mirror_focus_in :: proc(event: js.Event) {
	input := cast(^Browser_Input)event.user_data
	if input == nil || input.host == nil || input.accessibility == nil { return }
	input.mirror_active = true
	input.dom_focus_known = false
	input.focused = true
	_ = alicorn.hosted_runtime_focus_changed(input.host, true, input.keyboard_modality)
	input.wake(input.wake_data)
}

@(private="file")
browser_mirror_focus_out :: proc(event: js.Event) {
	input := cast(^Browser_Input)event.user_data
	if input == nil || input.accessibility == nil { return }
	scratch := browser_scratch_make()
	if scratch.arena == nil { return }
	previous_temp := context.temp_allocator
	context.temp_allocator = scratch.allocator
	defer {
		context.temp_allocator = previous_temp
		browser_scratch_destroy(&scratch)
	}
	switch browser_mirror_root_key(input, "alicornFocusNext") {
	case "mirror":
	case "canvas":
		if input.composition_active { browser_input_cancel_composition(input) }
		input.mirror_active = false
	case:
		browser_input_focus_lost(input)
	}
}

// browser_input_update_mirror_area puts the focused mirrored field at the caret,
// so an input method's candidate window opens beside the text being edited.
browser_input_update_mirror_area :: proc(input: ^Browser_Input) {
	rt, status := alicorn.hosted_runtime_borrow(input.host)
	if status != .Ok || input.accessibility == nil { return }
	area, ok := alicorn.text_input_area(rt, alicorn.focused_node(rt))
	if !ok { return }
	canvas := js.get_bounding_client_rect(input.canvas_id)
	left := canvas.x + f64(area.rect.x+area.cursor_x)
	top := canvas.y + f64(area.rect.y+area.rect.h)
	if input.mirror_geometry_valid && input.mirror_left == left && input.mirror_top == top { return }
	style_buffer: [32]byte
	js.set_element_style(input.accessibility.root_id, "left", fmt.bprintf(style_buffer[:], "%.2fpx", left))
	js.set_element_style(input.accessibility.root_id, "top", fmt.bprintf(style_buffer[:], "%.2fpx", top))
	input.mirror_left, input.mirror_top, input.mirror_geometry_valid = left, top, true
}
