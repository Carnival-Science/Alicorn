package alicorn

import "core:math"

// interaction_scope_register installs one retained input scope for the next
// completed description. The owner must be a node described in the current
// frame and remain stable while the component is mounted. State is borrowed by
// callbacks until the scope is replaced or the Runtime is destroyed.
interaction_scope_register :: proc(
	rt: ^Runtime,
	owner: Node_ID,
	state: rawptr,
	options: Interaction_Scope_Options,
) -> bool {
	if rt == nil || !rt.frame_open || owner == 0 { return false }
	_, declared := rt.seen[owner]
	if !declared { return false }
	options := options
	options.semantic_actions &= INTERACTION_SCOPE_SEMANTIC_ACTIONS
	// Publish the accepted value actions on the owner's semantic description
	// when it is still open. semantic_description merges them too, so either
	// call order publishes the same set.
	if options.semantic_actions != {} {
		for index := len(rt.pending)-1; index >= 0; index -= 1 {
			pending := &rt.pending[index]
			if pending.kind != .Description || pending.description.id != owner { continue }
			pending.semantic.actions += options.semantic_actions
			break
		}
	}
	scope := Retained_Interaction_Scope{owner=owner, state=state, options=options}
	for index in 0..<len(rt.pending_interaction_scopes) {
		if rt.pending_interaction_scopes[index].owner == owner {
			rt.pending_interaction_scopes[index] = scope
			return true
		}
	}
	append(&rt.pending_interaction_scopes, scope)
	return true
}

// interaction_event_next consumes one queued key or pointer event for owner.
// Input handlers run during native event dispatch, while this call runs during
// description so the component can use the application's current data slice.
interaction_event_next :: proc(rt: ^Runtime, owner: Node_ID) -> (event: Interaction_Event, found: bool) {
	if rt == nil { return }
	rt.interaction_current_event_owner = 0
	rt.interaction_current_event = {}
	rt.interaction_current_event_valid = false
	rt.interaction_current_pointer_capture_sequence = 0
	if owner == 0 || !rt.frame_open { return }
	for index in 0..<len(rt.interaction_events) {
		record := rt.interaction_events[index]
		if record.owner != owner || record.deferred_for_pointer_capture { continue }
		if input_waits(rt) { return }
		event = record.event
		rt.interaction_current_event_owner = owner
		rt.interaction_current_event = event
		rt.interaction_current_event_valid = true
		rt.interaction_current_pointer_capture_sequence = record.pointer_capture_sequence
		for next in index+1..<len(rt.interaction_events) {
			rt.interaction_events[next-1] = rt.interaction_events[next]
		}
		_ = pop(&rt.interaction_events)
		found = true
		interaction_consumption_note(rt, owner, "key or pointer event for")
		if len(rt.interaction_events) > 0 {
			invalidate_window(rt, "pending scoped interaction input")
		}
		return
	}
	return
}

// interaction_semantic_action_next consumes one assistive-technology value
// request (Increment, Decrement, or a numeric Set_Value) for owner. Only scopes
// that list the action in Interaction_Scope_Options.semantic_actions receive
// it. Read it during description, beside interaction_event_next, and apply it
// to the component's own value with the component's own step.
//
// Permission is checked again when the request is consumed: if the owner's
// scope registered in this description no longer accepts the action, the
// request is dropped rather than delivered.
interaction_semantic_action_next :: proc(rt: ^Runtime, owner: Node_ID) -> (request: Interaction_Semantic_Action, found: bool) {
	if rt == nil || owner == 0 || !rt.frame_open { return }
	accepted := interaction_scope_current_semantic_actions(rt, owner)
	index := 0
	for index < len(rt.interaction_semantic_actions) {
		record := rt.interaction_semantic_actions[index]
		if record.owner != owner {
			index += 1
			continue
		}
		if input_waits(rt) { return }
		ordered_remove(&rt.interaction_semantic_actions, index)
		if record.request.action not_in accepted {
			record_trace(rt, .Action, owner, "scoped semantic action dropped: the owner no longer accepts it")
			continue
		}
		interaction_consumption_note(rt, owner, "assistive action on")
		if len(rt.interaction_semantic_actions) > 0 {
			invalidate_window(rt, "pending scoped semantic action")
		}
		return record.request, true
	}
	return
}

// interaction_scope_current_semantic_actions returns what owner accepts now:
// the scope it registered in the description being built, or, before it has
// registered in this description, the scope it published last.
@(private)
interaction_scope_current_semantic_actions :: proc(rt: ^Runtime, owner: Node_ID) -> Semantic_Actions {
	for scope in rt.pending_interaction_scopes {
		if scope.owner == owner { return scope.options.semantic_actions }
	}
	for scope in rt.interaction_scopes {
		if scope.owner == owner { return scope.options.semantic_actions }
	}
	return {}
}

// Interaction_Semantic_Action_Route is what happened to a value action
// offered to interaction scopes.
//   Not_Routed: no scope accepts the action; the request keeps its other routes.
//   Queued: the accepting scope receives it during its next description.
//   Rejected: a scope accepts the action, but this request cannot be delivered
//     (no numeric value, a non-finite value, or a full queue). The request must
//     fail rather than reach an unrelated route in its place.
@(private)
Interaction_Semantic_Action_Route :: enum u8 { Not_Routed, Queued, Rejected }

// interaction_scope_queue_semantic_action delivers a value action to the scope
// whose owner published it, when that scope opted in.
@(private)
interaction_scope_queue_semantic_action :: proc(
	rt: ^Runtime,
	owner: Node_ID,
	action: Semantic_Action,
	numeric_value: f64,
	has_numeric_value: bool,
) -> Interaction_Semantic_Action_Route {
	if rt == nil || owner == 0 || action not_in INTERACTION_SCOPE_SEMANTIC_ACTIONS { return .Not_Routed }
	for scope in rt.interaction_scopes {
		if scope.owner != owner || action not_in scope.options.semantic_actions { continue }
		if action == .Set_Value && !has_numeric_value {
			record_trace(rt, .Action, owner, "scoped Set_Value rejected: no numeric value")
			return .Rejected
		}
		if has_numeric_value && (math.is_nan(numeric_value) || math.is_inf(numeric_value)) {
			record_trace(rt, .Action, owner, "scoped semantic action rejected: non-finite value")
			return .Rejected
		}
		if len(rt.interaction_semantic_actions) >= SEMANTIC_REQUEST_QUEUE_CAPACITY {
			record_trace(rt, .Action, owner, "scoped semantic action rejected: queue full")
			return .Rejected
		}
		append(&rt.interaction_semantic_actions, Interaction_Semantic_Action_Record{
			owner=owner,
			request=Interaction_Semantic_Action{
				action=action,
				numeric_value=numeric_value if has_numeric_value else 0,
				has_numeric_value=has_numeric_value,
			},
		})
		invalidate_window(rt, "scoped component semantic action")
		return .Queued
	}
	return .Not_Routed
}

// interaction_pointer_capture_begin captures the pointer sequence from the
// scoped Down event most recently returned by interaction_event_next. Capture
// is therefore explicit and cannot be started by an unrelated description.
interaction_pointer_capture_begin :: proc(rt: ^Runtime, owner: Node_ID) -> bool {
	if rt == nil || !rt.frame_open || owner == 0 ||
		!rt.interaction_current_event_valid || rt.interaction_current_event_owner != owner {
		return false
	}
	event := rt.interaction_current_event
	sequence := rt.interaction_current_pointer_capture_sequence
	if event.kind != .Pointer || event.pointer.kind != .Down || event.pointer.button == 0 ||
		sequence == 0 || sequence != rt.scoped_pointer_capture_candidate_sequence ||
		owner != rt.scoped_pointer_capture_candidate_owner {
		return false
	}
	modal_root := modal_overlay_root(rt)
	if modal_root != 0 && !node_is_in_modal_overlay(rt, owner, modal_root) { return false }
	if rt.scoped_pointer_capture_owner != 0 { return false }
	// A scoped capture explicitly claims this press. It wins over a pending
	// built-in drag source so a custom XY pad or drawing surface receives the
	// complete sequence rather than being preempted after the drag threshold.
	if rt.drag.phase != .Idle {
		drag_cancel_session(rt)
	}
	// A canvas that offers a file for the part pressed still does.
	if rt.file_drag.pressed != owner { rt.file_drag.pressed = 0 }
	// A drag may have started or completed in the same native event batch
	// before this description could claim the scoped Down. The scope wins that
	// gesture; don't publish a deferred drag event or cancellation.
	drag_event_clear(rt)
	// The Down passed through retained hit testing before the scope consumed it.
	// Disarm that built-in press so the same sequence cannot also activate a
	// Button or leave a text-selection drag behind.
	if captured := rt.captured_node; captured != 0 {
		if node, found := rt.nodes[captured]; found && node != nil && node.pressed {
			node.pressed = false
			invalidate_interaction_paint(rt, captured, "scoped pointer capture claimed press")
		}
		if node, found := rt.nodes[captured]; found && node != nil && node.kind == .Split_Handle {
			if split_owner, owner_found := rt.nodes[node.split_owner]; owner_found && split_owner != nil {
				split_owner.split_dragging = false
				invalidate_interaction_paint(rt, split_owner.id, "scoped pointer capture claimed split press")
			}
		}
		if rt.text_field_selection_owner == captured { text_field_pointer_selection_cancel(rt) }
		rt.captured_node = 0
	}
	// Scrollbar thumbs keep their own drag owner in addition to captured_node.
	// Clear it too, or the built-in offset update would run beside the scoped
	// component's captured move stream.
	if rt.scrollbar_drag_node != 0 { rt.scrollbar_drag_node = 0 }
	rt.activation_node = 0
	for index in 0..<len(rt.interaction_events) {
		if rt.interaction_events[index].pointer_capture_sequence == sequence {
			rt.interaction_events[index].pointer_capture_sequence = 0
			rt.interaction_events[index].deferred_for_pointer_capture = false
		}
	}
	if rt.scoped_pointer_capture_candidate_ended {
		rt.scoped_pointer_capture_owner = 0
		rt.scoped_pointer_capture_button = 0
	} else {
		rt.scoped_pointer_capture_owner = owner
		rt.scoped_pointer_capture_button = event.pointer.button
	}
	interaction_scope_pointer_candidate_reset(rt)
	return true
}

// interaction_pointer_capture_release ends an owned pointer sequence without
// synthesizing an Up event. Native cancellation still arrives as Cancel.
interaction_pointer_capture_release :: proc(rt: ^Runtime, owner: Node_ID) -> bool {
	if rt == nil || !rt.frame_open || owner == 0 || rt.scoped_pointer_capture_owner != owner { return false }
	rt.scoped_pointer_capture_owner = 0
	rt.scoped_pointer_capture_button = 0
	return true
}

// interaction_pointer_capture_owner returns the scoped component currently
// receiving captured pointer motion. Built-in slider, split, and scrollbar
// capture is intentionally reported separately through pointer_capture_owner.
interaction_pointer_capture_owner :: proc(rt: ^Runtime) -> Node_ID {
	if rt == nil { return 0 }
	return rt.scoped_pointer_capture_owner
}

// interaction_pointer_capture_pending reports that a scoped Down has not yet
// reached its claiming description. Hosts use this short-lived state to keep
// drag arbitration from consuming the remaining events in that pointer batch.
interaction_pointer_capture_pending :: proc(rt: ^Runtime) -> bool {
	return rt != nil && rt.scoped_pointer_capture_candidate_sequence != 0 &&
		interaction_scope_owner_active(rt, rt.scoped_pointer_capture_candidate_owner)
}

@(private)
interaction_scope_pointer_candidate_reset :: proc(rt: ^Runtime) {
	if rt == nil { return }
	rt.scoped_pointer_capture_candidate_owner = 0
	rt.scoped_pointer_capture_candidate_button = 0
	rt.scoped_pointer_capture_candidate_sequence = 0
	rt.scoped_pointer_capture_candidate_ended = false
}

@(private)
interaction_scope_pointer_candidate_discard :: proc(rt: ^Runtime, preserve_down := false) {
	if rt == nil { return }
	sequence := rt.scoped_pointer_capture_candidate_sequence
	if sequence == 0 {
		interaction_scope_pointer_candidate_reset(rt)
		return
	}
	write := 0
	for index in 0..<len(rt.interaction_events) {
		record := rt.interaction_events[index]
		if record.pointer_capture_sequence == sequence {
			if !preserve_down || record.event.kind != .Pointer || record.event.pointer.kind != .Down {
				continue
			}
			record.pointer_capture_sequence = 0
			record.deferred_for_pointer_capture = false
		}
		rt.interaction_events[write] = record
		write += 1
	}
	for len(rt.interaction_events) > write { _ = pop(&rt.interaction_events) }
	interaction_scope_pointer_candidate_reset(rt)
}

@(private)
interaction_scope_pointer_candidate_has_queued_down :: proc(rt: ^Runtime) -> bool {
	if rt == nil || rt.scoped_pointer_capture_candidate_sequence == 0 { return false }
	for record in rt.interaction_events {
		if record.pointer_capture_sequence == rt.scoped_pointer_capture_candidate_sequence &&
			record.event.kind == .Pointer && record.event.pointer.kind == .Down {
			return true
		}
	}
	return false
}

@(private)
interaction_scope_enqueue_captured_pointer :: proc(rt: ^Runtime, event: Pointer_Event, target: Node_ID) -> bool {
	if rt == nil { return false }
	owner := rt.scoped_pointer_capture_owner
	if owner == 0 || !interaction_scope_owner_active(rt, owner) { return false }
	append(&rt.interaction_events, Interaction_Event_Record{
		owner=owner,
		event=Interaction_Event{kind=.Pointer, pointer=event, target=target},
	})
	return true
}

// interaction_scope_cancel_pointer_capture queues one cancellation before
// forgetting the owner. It is called by the same host cancellation boundary
// that clears built-in slider, split, scrollbar and text-selection capture.
@(private)
interaction_scope_cancel_pointer_capture :: proc(rt: ^Runtime) -> bool {
	if rt == nil { return false }
	if rt.scoped_pointer_capture_owner == 0 {
		if !interaction_pointer_capture_pending(rt) || rt.scoped_pointer_capture_candidate_ended { return false }
		owner := rt.scoped_pointer_capture_candidate_owner
		button := rt.scoped_pointer_capture_candidate_button
		append(&rt.interaction_events, Interaction_Event_Record{
			owner=owner,
			event=Interaction_Event{kind=.Pointer, pointer=Pointer_Event{kind=.Cancel, button=button}, target=owner},
			pointer_capture_sequence=rt.scoped_pointer_capture_candidate_sequence,
			deferred_for_pointer_capture=true,
		})
		rt.scoped_pointer_capture_candidate_ended = true
		invalidate_window(rt, "pending scoped pointer capture canceled")
		return true
	}
	owner := rt.scoped_pointer_capture_owner
	button := rt.scoped_pointer_capture_button
	queued := interaction_scope_enqueue_captured_pointer(
		rt,
		Pointer_Event{kind=.Cancel, button=button},
		owner,
	)
	rt.scoped_pointer_capture_owner = 0
	rt.scoped_pointer_capture_button = 0
	if queued { invalidate_window(rt, "scoped pointer capture canceled") }
	return true
}

// interaction_after_frame_register schedules a one-shot callback after the
// next completed description has reconciled and laid out. It may be called
// from an application input callback before that description begins. The
// caller keeps state alive until the callback runs.
interaction_after_frame_register :: proc(
	rt: ^Runtime,
	state: rawptr,
	callback: Interaction_After_Frame_Proc,
	loc := #caller_location,
) -> bool {
	if rt == nil || callback == nil { return false }
	source := Source_Site{loc.file_path, int(loc.line), int(loc.column), "after frame"}
	// A request carried over from a discarded description is the same request
	// when the next description makes it again.
	for &carried in rt.interaction_after_frame[:min(rt.description_turn.carried_callbacks, len(rt.interaction_after_frame))] {
		if !carried.repeated && carried.state == state && carried.callback == callback {
			carried.repeated = true
			return true
		}
	}
	append(&rt.interaction_after_frame, Retained_After_Frame_Callback{state=state, callback=callback, source=source})
	return true
}

// interaction_scope_has_input is a cheap host hint. Routing still checks the
// scope's key and pointer filters against the actual event.
interaction_scope_has_input :: proc(rt: ^Runtime) -> bool {
	return rt != nil && len(rt.interaction_scopes) > 0
}

@(private)
interaction_scope_accepts_text_input_key :: proc(
	options: Interaction_Scope_Options,
	key: Application_Key,
	composition_active: bool,
) -> bool {
	if application_key_can_preempt_text_field(key, composition_active) { return true }
	// IME composition owns every key that the scope did not explicitly yield
	// through composition_yield_keys; text_preempt_keys never overrides it.
	if composition_active { return false }
	return key in options.text_preempt_keys
}

@(private)
interaction_scope_for_key :: proc(
	rt: ^Runtime,
	key: Application_Key,
	composition_active: bool,
	text_input_focused := false,
) -> (owner: Node_ID, found: bool) {
	if rt == nil { return }
	for i := len(rt.interaction_scopes)-1; i >= 0; i -= 1 {
		scope := rt.interaction_scopes[i]
		if !scope.options.modal || key not_in scope.options.keys { continue }
		if composition_active && key in scope.options.composition_yield_keys { continue }
		if text_input_focused && !interaction_scope_accepts_text_input_key(scope.options, key, composition_active) { continue }
		return scope.owner, true
	}
	ancestor := rt.focused
	for ancestor != 0 {
		for scope in rt.interaction_scopes {
			if scope.owner != ancestor || key not_in scope.options.keys { continue }
			if composition_active && key in scope.options.composition_yield_keys { continue }
			if text_input_focused && !interaction_scope_accepts_text_input_key(scope.options, key, composition_active) { continue }
			return scope.owner, true
		}
		node, exists := rt.nodes[ancestor]
		if !exists || node == nil { break }
		ancestor = node.parent
	}
	return
}

// interaction_scope_dispatch_key queues a key for the focused component (or
// the topmost matching modal scope). Native text composition can retain keys
// explicitly listed in composition_yield_keys. When a text-input owner is
// focused, text_preempt_keys widens the command vocabulary the scope receives.
interaction_scope_dispatch_key :: proc(
	rt: ^Runtime,
	key: Application_Key,
	composition_active := false,
	text_input_focused := false,
	modifiers: Input_Modifiers = {},
	repeat := false,
) -> bool {
	activation := (key == .Return || key == .Toggle) && !composition_active && !text_input_focused
	target: Node_ID
	if activation {
		target, _ = focused_activation_target(rt, .Enter if key == .Return else .Space)
	}
	// A held key presses a control once. The repeats go nowhere, so they cannot
	// accept whatever the first press opened.
	if repeat && target != 0 { return true }
	// Word and line movement belong to a built-in field's editing even when a
	// scope preempts the unmodified key.
	if text_input_focused && (modifiers.control || modifiers.alt || modifiers.super) &&
	   (key == .Left || key == .Right || key == .Home || key == .End) {
		if node, exists := rt.nodes[rt.focused]; exists && node != nil && node.kind == .Text_Field { return false }
	}
	owner, found := interaction_scope_for_key(rt, key, composition_active, text_input_focused)
	// Modified Enter and Space are commands, not presses.
	pressable := target != 0 && modifiers == {}
	if !found {
		// No component claims the key, so a button or checkbox gets it before the
		// application does: always inside a dialog, and elsewhere when its focus
		// ring shows. A button that was only clicked leaves Space to the
		// application's own shortcuts.
		if pressable && (rt.focus_visible || modal_overlay_root(rt) != 0) {
			return activate_focused(rt, .Enter if key == .Return else .Space)
		}
		return false
	}
	for scope in rt.interaction_scopes {
		if scope.owner != owner || !scope.options.modal { continue }
		// A modal scope receives its keys wherever focus is, but a focused
		// button inside it still answers its own Enter and Space. A component
		// that is not modal keeps them: it owns the controls it contains.
		if pressable && node_is_within(rt, target, owner) {
			return activate_focused(rt, .Enter if key == .Return else .Space)
		}
		if repeat && key == .Return { return true }
		break
	}
	append(&rt.interaction_events, Interaction_Event_Record{
		owner=owner,
		event=Interaction_Event{kind=.Key, key=key, modifiers=modifiers},
	})
	invalidate_window(rt, "scoped component keyboard input")
	return true
}

@(private)
interaction_pointer_kind :: proc(event: Pointer_Event) -> (kind: Interaction_Pointer_Kind, found: bool) {
	if event.kind != .Down { return }
	switch event.button {
	case POINTER_BUTTON_PRIMARY: return .Primary_Down, true
	case POINTER_BUTTON_SECONDARY: return .Secondary_Down, true
	case: return
	}
}

@(private)
interaction_scope_for_pointer :: proc(
	rt: ^Runtime,
	event: Pointer_Event,
	target: Node_ID,
) -> (owner: Node_ID, found: bool) {
	if rt == nil { return }
	kind, supported := interaction_pointer_kind(event)
	if !supported { return }
	for i := len(rt.interaction_scopes)-1; i >= 0; i -= 1 {
		scope := rt.interaction_scopes[i]
		if scope.options.modal && kind in scope.options.pointers { return scope.owner, true }
	}
	ancestor := target
	for ancestor != 0 {
		for scope in rt.interaction_scopes {
			if scope.owner == ancestor && kind in scope.options.pointers { return scope.owner, true }
		}
		node, exists := rt.nodes[ancestor]
		if !exists || node == nil { break }
		ancestor = node.parent
	}
	return
}

interaction_scope_dispatch_pointer :: proc(
	rt: ^Runtime,
	event: Pointer_Event,
	target: Node_ID,
) -> bool {
	if rt == nil { return false }
	if rt.scoped_pointer_capture_owner != 0 &&
		(event.kind == .Move || event.kind == .Up || event.kind == .Cancel) {
		owner := rt.scoped_pointer_capture_owner
		// The runtime draws an area by itself, without a description for each movement.
		if event.kind == .Move && canvas_area_moved(rt, owner, event.x, event.y) { return true }
		button_matches := event.kind != .Up || event.button == 0 || event.button == rt.scoped_pointer_capture_button
		if button_matches && interaction_scope_enqueue_captured_pointer(rt, event, owner) {
			if event.kind == .Up || event.kind == .Cancel {
				rt.scoped_pointer_capture_owner = 0
				rt.scoped_pointer_capture_button = 0
			} else {
				invalidate_window(rt, "scoped pointer capture moved")
			}
			return true
		}
		if !interaction_scope_owner_active(rt, owner) {
			rt.scoped_pointer_capture_owner = 0
			rt.scoped_pointer_capture_button = 0
		}
	}
	if rt.scoped_pointer_capture_candidate_sequence != 0 &&
		!rt.scoped_pointer_capture_candidate_ended &&
		(event.kind == .Move || event.kind == .Up || event.kind == .Cancel) {
		owner := rt.scoped_pointer_capture_candidate_owner
		button_matches := event.kind != .Up || event.button == 0 ||
			event.button == rt.scoped_pointer_capture_candidate_button
		if button_matches && interaction_scope_owner_active(rt, owner) {
			append(&rt.interaction_events, Interaction_Event_Record{
				owner=owner,
				event=Interaction_Event{kind=.Pointer, pointer=event, target=owner},
				pointer_capture_sequence=rt.scoped_pointer_capture_candidate_sequence,
				deferred_for_pointer_capture=true,
			})
			if event.kind == .Up || event.kind == .Cancel {
				rt.scoped_pointer_capture_candidate_ended = true
			} else {
				invalidate_window(rt, "pending scoped pointer capture moved")
			}
			return true
		}
	}
	owner, found := interaction_scope_for_pointer(rt, event, target)
	if !found { return false }
	sequence: u64
	if event.kind == .Down {
		// A second press before the next description makes the earlier sequence
		// ineligible for capture. Preserve its Down for ordinary component input,
		// but discard the motion that only belonged to a possible capture.
		interaction_scope_pointer_candidate_discard(rt, preserve_down=true)
		if rt.scoped_pointer_capture_next_sequence == 0 { rt.scoped_pointer_capture_next_sequence = 1 }
		sequence = rt.scoped_pointer_capture_next_sequence
		rt.scoped_pointer_capture_next_sequence += 1
		rt.scoped_pointer_capture_candidate_owner = owner
		rt.scoped_pointer_capture_candidate_button = event.button
		rt.scoped_pointer_capture_candidate_sequence = sequence
		rt.scoped_pointer_capture_candidate_ended = false
	}
	append(&rt.interaction_events, Interaction_Event_Record{
		owner=owner,
		event=Interaction_Event{kind=.Pointer, pointer=event, target=target},
		pointer_capture_sequence=sequence,
	})
	return true
}

interaction_scope_dispatch_text_change :: proc(rt: ^Runtime, change: Text_Change) -> bool {
	if rt == nil || change.node == 0 { return false }
	ancestor := change.node
	for ancestor != 0 {
		for scope in rt.interaction_scopes {
			if scope.owner == ancestor && scope.options.on_text_change != nil &&
				scope.options.on_text_change(scope.state, rt, change) {
				invalidate_root(rt, "scoped component text change")
				return true
			}
		}
		node, exists := rt.nodes[ancestor]
		if !exists || node == nil { break }
		ancestor = node.parent
	}
	return false
}

@(private)
interaction_scope_owner_active :: proc(rt: ^Runtime, owner: Node_ID) -> bool {
	for scope in rt.interaction_scopes { if scope.owner == owner { return true } }
	return false
}

@(private)
interaction_scopes_publish :: proc(rt: ^Runtime) {
	region_input_keep_scopes(rt)
	old := rt.interaction_scopes
	rt.interaction_scopes = rt.pending_interaction_scopes
	rt.pending_interaction_scopes = old
	clear(&rt.pending_interaction_scopes)
	if owner := rt.scoped_pointer_capture_owner; owner != 0 {
		if !interaction_scope_owner_active(rt, owner) {
			rt.scoped_pointer_capture_owner = 0
			rt.scoped_pointer_capture_button = 0
		} else if modal_root := modal_overlay_root(rt); modal_root != 0 && !node_is_in_modal_overlay(rt, owner, modal_root) {
			// A modal opened during the captured description takes input priority.
			// Queue cancellation before filtering events against the newly
			// published scope set, so the component can retire its gesture once.
			_ = interaction_scope_cancel_pointer_capture(rt)
		}
	}
	if candidate := rt.scoped_pointer_capture_candidate_owner; candidate != 0 {
		if !interaction_scope_owner_active(rt, candidate) {
			interaction_scope_pointer_candidate_discard(rt)
		} else if !interaction_scope_pointer_candidate_has_queued_down(rt) {
			// The component consumed Down but did not claim the gesture in that
			// description. Its speculative Move/Up stream must not leak forward.
			interaction_scope_pointer_candidate_discard(rt)
		}
	}
	write := 0
	for record in rt.interaction_events {
		if !interaction_scope_owner_active(rt, record.owner) { continue }
		rt.interaction_events[write] = record
		write += 1
	}
	for len(rt.interaction_events) > write { _ = pop(&rt.interaction_events) }
	// A request for a scope that no longer accepts it is dropped, like input.
	semantic_write := 0
	for record in rt.interaction_semantic_actions {
		accepted := false
		for scope in rt.interaction_scopes {
			if scope.owner == record.owner && record.request.action in scope.options.semantic_actions {
				accepted = true
				break
			}
		}
		if !accepted { continue }
		rt.interaction_semantic_actions[semantic_write] = record
		semantic_write += 1
	}
	for len(rt.interaction_semantic_actions) > semantic_write { _ = pop(&rt.interaction_semantic_actions) }
	rt.interaction_current_event_owner = 0
	rt.interaction_current_event = {}
	rt.interaction_current_event_valid = false
	rt.interaction_current_pointer_capture_sequence = 0
}

@(private)
interaction_after_frame_dispatch :: proc(rt: ^Runtime) -> (ran: bool) {
	if rt == nil { return false }
	rt.description_turn.carried_callbacks = 0
	callbacks := rt.interaction_after_frame
	rt.interaction_after_frame = rt.dispatching_after_frame
	rt.dispatching_after_frame = callbacks
	clear(&rt.interaction_after_frame)
	for callback in rt.dispatching_after_frame {
		if callback.callback == nil { continue }
		invalidated := rt.invalidated
		callback.callback(callback.state, rt)
		if rt.invalidated && !invalidated { description_log_callback(rt, callback.source) }
		ran = true
	}
	clear(&rt.dispatching_after_frame)
	return ran
}
