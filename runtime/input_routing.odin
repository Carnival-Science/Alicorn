package alicorn

// The routing order below is shared by the SDL3 WebGPU host, the web host and
// testui, so a headless test sees the order an application ships with. A host
// translates platform events and supplies the steps only it can perform; it
// does not reorder them. Change the order here, never in one caller.
// testui/dispatch_parity_test.odin holds the regression tests.

Key_Route_Result :: enum {
	Unhandled,
	Handled,
	// The key is left for the platform on purpose, such as a browser paste.
	Platform,
	Failed,
}

// Application_Key_Down is one host-normalized key press.
Application_Key_Down :: struct {
	// key_event carries the logical key, modifiers, repeat, text focus,
	// composition state and, when the key has one, the Application_Key.
	key_event: Key_Event,
	overlay_key: Context_Menu_Key,
	text_key: Application_Text_Key_Event,
	has_text_key: bool,
}

Application_Key_Route_Host :: struct {
	data: rawptr,
	// offer resolves bindings, then interaction scopes and the application.
	offer: proc(data: rawptr, event: Key_Event) -> Key_Route_Result,
	// text_key edits the focused text owner.
	text_key: proc(data: rawptr, event: Application_Text_Key_Event) -> Key_Route_Result,
	// Optional. Escape cancels an active composition before anything else sees
	// it. A host whose input method cancels its own composition leaves it nil.
	cancel_composition: proc(data: rawptr) -> Key_Route_Result,
	// Cancels the live drag, releases the pointer and notifies the application,
	// normally through application_cancel_pointer.
	cancel_drag: proc(data: rawptr) -> Key_Route_Result,
	// Optional. Native top-level menu navigation precedes composition
	// cancellation and every other key consumer, matching the reference host's
	// Windows menu hook.
	menu_navigation: proc(data: rawptr) -> Key_Route_Result,
	// Optional. Menus, accelerators and diagnostics that precede the application.
	shortcuts: proc(data: rawptr) -> Key_Route_Result,
	// Optional. Replaces ordinary focus traversal.
	tab: proc(data: rawptr, reverse: bool) -> Key_Route_Result,
	// Control+Tab is application navigation and is consumed even when unused,
	// except where the platform reserves it.
	keeps_control_tab: bool,
	// Focus is on a platform control the Runtime cannot focus, which keeps its
	// own activation.
	control_unfocused: bool,
}

// application_route_key_down resolves one key press. Escape ends one
// interaction, in this order: composition, live drag, transient popup, then the
// scopes and application. Holding it does not go on to end the next one.
application_route_key_down :: proc(
	rt: ^Runtime,
	host: Application_Key_Route_Host,
	input: Application_Key_Down,
) -> Key_Route_Result {
	if rt == nil { return .Failed }
	escape := input.key_event.key == .Escape
	if escape && input.key_event.repeat && rt.escape_press_resolved { return .Handled }
	result := application_route_key_press(rt, host, input)
	if escape { rt.escape_press_resolved = result == .Handled }
	return result
}

@(private="file")
application_route_key_press :: proc(
	rt: ^Runtime,
	host: Application_Key_Route_Host,
	input: Application_Key_Down,
) -> Key_Route_Result {
	event := input.key_event
	composing := event.composition_active
	shift := event.input_modifiers.shift
	control := event.input_modifiers.control

	if host.menu_navigation != nil {
		if result := host.menu_navigation(host.data); result != .Unhandled { return result }
	}
	if event.key == .Escape && composing && host.cancel_composition != nil {
		return host.cancel_composition(host.data)
	}
	if event.key == .Escape && !composing && (drag_is_active(rt) || rt.file_drag.pressed != 0) {
		return host.cancel_drag(host.data)
	}
	if application_dispatch_overlay_key(
		rt, input.overlay_key, is_tab=event.key == .Tab, reverse_tab=shift, repeat=event.repeat,
	) {
		return .Handled
	}
	if !composing && host.shortcuts != nil {
		if result := host.shortcuts(host.data); result != .Unhandled { return result }
	}
	activates := event.key == .Return || event.key == .Space
	if !host.control_unfocused || !activates {
		if result := host.offer(host.data, event); result != .Unhandled { return result }
	}
	if event.key == .Tab && control && host.keeps_control_tab { return .Handled }
	if event.text_input_focused && !composing && input.has_text_key {
		if result := host.text_key(host.data, input.text_key); result != .Unhandled { return result }
	}
	if event.key == .Tab && !control {
		if host.tab != nil { return host.tab(host.data, shift) }
		return .Handled if application_dispatch_tab_focus(rt, shift) else .Unhandled
	}
	if host.control_unfocused { return .Unhandled }

	// A focused text owner keeps the keys its command policy did not give away,
	// so a scope is not offered them a second time here.
	if key := event.application_key; event.has_application_key && application_key_reaches_controls(key) &&
	   (!event.text_input_focused || application_key_can_preempt_text_field(key, composing)) {
		if application_route_focused_control_key(rt, key, event.input_modifiers, repeat=event.repeat) {
			return .Handled
		}
	}
	if event.key == .Return && !event.repeat && !composing && event.input_modifiers == {} {
		if node, found := rt.nodes[rt.focused]; found && node.kind == .Text_Field &&
		   text_field_request_submit(rt, node.id) {
			return .Handled
		}
	}
	return .Unhandled
}

@(private)
application_key_reaches_controls :: proc(key: Application_Key) -> bool {
	#partial switch key {
	case .Toggle, .Return, .Left, .Right, .Up, .Down, .Page_Up, .Page_Down, .Home, .End:
		return true
	case:
		return false
	}
}

// application_text_input_owner is the focused node that receives committed text
// and composition, or zero. An open select owns text for its type-ahead.
application_text_input_owner :: proc(rt: ^Runtime) -> Node_ID {
	if rt == nil { return 0 }
	owner := rt.focused
	info, found := node_info(rt, owner)
	if !found || !info.active || !info.focusable || info.disabled ||
		text_input_target_is_suspended(rt, owner) {
		return 0
	}
	if info.kind == .Text_Field || info.text_input_target || select_wants_text_input(rt) {
		return owner
	}
	return 0
}

// application_key_from_spec maps a physical key chord to the command
// vocabulary. Character-ambiguous shortcuts are withheld from a text owner.
application_key_from_spec :: proc(
	key: Key_Spec,
	modifiers: Input_Modifiers,
	text_input_focused := false,
) -> (mapped: Application_Key, ok: bool) {
	primary := modifiers.control
	when ODIN_OS == .Darwin { primary = modifiers.super }
	shift := modifiers.shift
	#partial switch key {
	case .Tab:
		if modifiers.control { return .Tab_Previous if shift else .Tab_Next, true }
	case .Escape: return .Escape, true
	case .Return: return .Return, true
	case .Space: return .Toggle, true
	case .F2: return .Workspace_Rename, true
	case .F3: return .Find_Previous if shift else .Find_Next, true
	case .F10:
		if shift { return .Context_Menu, true }
	case .Left: return .Left, true
	case .Right: return .Right, true
	case .Up: return .Up, true
	case .Down: return .Down, true
	case .Page_Up: return .Page_Up, true
	case .Page_Down: return .Page_Down, true
	case .Home: return .Home, true
	case .End: return .End, true
	case .One:
		if !text_input_focused { return .Command_1, true }
	case .Two:
		if !text_input_focused { return .Command_2, true }
	case .Three:
		if !text_input_focused { return .Command_3, true }
	case .O:
		if primary { return .Open_Repository, true }
	case .P:
		if primary && shift { return .Open_Command_Palette, true }
	case .F:
		if primary { return .Workspace_Search if shift else .Find, true }
		if !text_input_focused { return .Fit_Selection, true }
	case .Equal:
		if primary { return .Zoom_In, true }
	case .Minus:
		if primary { return .Zoom_Out, true }
	case .Zero:
		if primary { return .Zoom_Reset, true }
	case:
	}
	return {}, false
}

// application_text_key_from_spec maps a physical key chord to the editing intent
// the platform's conventions give it.
application_text_key_from_spec :: proc(
	key: Key_Spec,
	modifiers: Input_Modifiers,
) -> (event: Application_Text_Key_Event, ok: bool) {
	primary, word, document := modifiers.control, modifiers.control, modifiers.control
	line := false
	when ODIN_OS == .Darwin {
		primary, word, document = modifiers.super, modifiers.alt, modifiers.super
		line = modifiers.super
	}
	#partial switch key {
	case .Left: event.key = .Line_Start if line else (.Word_Left if word else .Left)
	case .Right: event.key = .Line_End if line else (.Word_Right if word else .Right)
	case .Home: event.key = .Document_Start if document else .Home
	case .End: event.key = .Document_End if document else .End
	case .Up:
		when ODIN_OS == .Darwin {
			event.key = .Document_Start if document else .Up
		} else { event.key = .Up }
	case .Down:
		when ODIN_OS == .Darwin {
			event.key = .Document_End if document else .Down
		} else { event.key = .Down }
	case .Page_Up: event.key = .Page_Up
	case .Page_Down: event.key = .Page_Down
	case .Backspace:
		event.key = .Delete_Line_Backward if line else (.Delete_Word_Backward if word else .Backspace)
	case .Delete:
		event.key = .Delete_Line_Forward if line else (.Delete_Word_Forward if word else .Delete)
	case .Tab: event.key = .Tab
	case .A, .C, .X, .V:
		// Editing chords take the primary modifier alone. Ctrl+Alt is AltGr on
		// many layouts, and shifted chords stay with the application.
		if !primary || modifiers.alt || modifiers.shift { return {}, false }
		#partial switch key {
		case .A: event.key = .Select_All
		case .C: event.key = .Copy
		case .X: event.key = .Cut
		case: event.key = .Paste
		}
	case .Z:
		if !primary || modifiers.alt { return {}, false }
		event.key = .Redo if modifiers.shift else .Undo
	case .Y:
		when ODIN_OS == .Darwin {
			return {}, false
		} else {
			if !modifiers.control || modifiers.alt || modifiers.shift { return {}, false }
			event.key = .Redo
		}
	case .Insert:
		when ODIN_OS == .Darwin {
			return {}, false
		} else {
			if modifiers.control == modifiers.shift || modifiers.alt { return {}, false }
			event.key = .Copy if modifiers.control else .Paste
		}
	case:
		return {}, false
	}
	event.shift = modifiers.shift
	event.control = modifiers.control
	event.alt = modifiers.alt
	event.super = modifiers.super
	return event, true
}

// application_route_text_key offers an editing intent to an application-owned
// text target and then to the built-in Text_Field.
application_route_text_key :: proc(
	rt: ^Runtime,
	state: rawptr,
	on_text_key: Application_Text_Key_Proc,
	on_text_change: Application_Text_Change_Proc,
	event: Application_Text_Key_Event,
) -> Application_Text_Field_Key_Result {
	if rt == nil { return .Unhandled }
	if application_dispatch_text_key(rt, state, on_text_key, event) {
		#partial switch event.key {
		case .Backspace, .Delete, .Delete_Word_Backward, .Delete_Word_Forward,
		     .Delete_Line_Backward, .Delete_Line_Forward, .Cut, .Paste, .Undo, .Redo:
			return .Edit
		case:
			return .Navigation
		}
	}
	result, change := application_route_text_field_key(rt, rt.focused, event)
	if result == .Edit { application_dispatch_text_change(rt, state, on_text_change, change) }
	return result
}

// application_route_text_input delivers committed text and composition. An open
// select takes commits as type-ahead. found is false when nothing can take the
// text; applied is false when a Text_Field rejected a preedit. selection_start
// and selection_length count characters unless selection_bytes is given.
application_route_text_input :: proc(
	rt: ^Runtime,
	state: rawptr,
	on_text_change: Application_Text_Change_Proc,
	on_text_input: Application_Text_Input_Proc,
	owner: Node_ID,
	kind: Application_Text_Input_Event_Kind,
	text := "",
	selection_start := 0,
	selection_length := 0,
	selection_bytes: Maybe([2]int) = nil,
) -> (found, applied: bool) {
	if rt == nil { return false, false }
	if kind == .Commit && select_typeahead(rt, text) { return true, true }
	kind := kind
	if kind == .Preedit && len(text) == 0 { kind = .Cancel }
	info, exists := node_info(rt, owner)
	if exists && info.kind == .Text_Field {
		switch kind {
		case .Commit:
			change := process_text_input(rt, owner, text)
			application_dispatch_text_change(rt, state, on_text_change, change)
		case .Preedit:
			return true, process_text_editing(rt, owner, text, selection_start, selection_length)
		case .Cancel:
			_ = cancel_text_composition(rt, owner, "text composition canceled")
		}
		return true, true
	}
	event := Application_Text_Input_Event{kind=kind, text=text}
	if bytes, given := selection_bytes.?; given {
		event.selection_start_byte, event.selection_end_byte = bytes[0], bytes[1]
	} else {
		event.selection_start_byte = utf8_character_index_to_byte_offset(text, selection_start)
		event.selection_end_byte = utf8_character_index_to_byte_offset(
			text, selection_start + max(selection_length, 0),
		)
	}
	// A cancellation still reaches an owner that was just suspended or removed.
	delivered := application_dispatch_text_input(
		rt, state, on_text_input, owner, event, require_live_target=kind != .Cancel,
	)
	return delivered, delivered
}

// application_cancel_pointer ends the pointer sequence in progress: retained
// capture is released, a live drag reports .Cancelled and on_pointer receives
// .Cancel, each once. It reports false when there was nothing to cancel.
application_cancel_pointer :: proc(
	rt: ^Runtime,
	state: rawptr,
	on_pointer: Application_Pointer_Proc,
	on_drag: Hosted_Drag_Proc,
) -> bool {
	if rt == nil { return false }
	captured := pointer_capture_owner(rt)
	scope_captured := interaction_pointer_capture_owner(rt) != 0 || interaction_pointer_capture_pending(rt)
	drag_was_active := drag_is_active(rt)
	if captured == 0 && !drag_was_active && !scope_captured && rt.file_drag.pressed == 0 { return false }
	cause := pointer_cause_begin(rt, .Cancel)
	_ = cancel_pointer_capture(rt)
	if drag_was_active && drag_is_active(rt) { _ = drag_cancel(rt) }
	if drag_event, pending := drag_event_take(rt); pending && on_drag != nil {
		on_drag(state, rt, drag_event)
	}
	if on_pointer != nil && !scope_captured {
		cancelled := Pointer_Event{kind=.Cancel}
		if key, ok := node_identity_key(rt, captured); ok { cancelled.target_key = key }
		on_pointer(state, rt, cancelled, captured)
	}
	cause_end(rt, cause)
	return true
}

// application_route_pointer runs one pointer transition in application
// coordinates: retained state, then drag delivery, then scopes and the
// application unless a menu or live drag owns the pointer, then the text menu.
application_route_pointer :: proc(
	rt: ^Runtime,
	state: rawptr,
	on_pointer: Application_Pointer_Proc,
	on_drag: Hosted_Drag_Proc,
	event: Pointer_Event,
) -> Node_ID {
	if rt == nil { return 0 }
	if file_drag_begins(rt, event) { return file_drag_run(rt, state, on_pointer, on_drag) }
	dispatched := event
	captured_split_move := false
	if event.kind == .Move {
		if captured, found := rt.nodes[rt.captured_node]; found && captured != nil && captured.kind == .Split_Handle {
			captured_split_move = true
		}
	}
	target := process_pointer(rt, dispatched)
	if key, ok := node_identity_key(rt, target); ok { dispatched.target_key = key }
	// A captured split keeps its application callback, a live drag consumes the
	// event, and an open context menu owns pointer input.
	drag_event_dispatched := false
	if drag_event, pending := drag_event_take(rt); pending {
		drag_event_dispatched = true
		if on_drag != nil { on_drag(state, rt, drag_event) }
	}
	blocked_by_drag := (drag_event_dispatched || drag_is_active(rt)) && !captured_split_move &&
		interaction_pointer_capture_owner(rt) == 0 && !interaction_pointer_capture_pending(rt)
	if (on_pointer != nil || interaction_scope_has_input(rt)) &&
	   !context_menu_pointer_consumed(rt) && !blocked_by_drag {
		_ = application_dispatch_pointer(rt, state, on_pointer, dispatched, target)
	}
	_ = text_menu_offer_pointer(rt, dispatched, target)
	return target
}
