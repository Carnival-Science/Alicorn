package alicorn
import "core:fmt"
import "core:mem"

trace_current_cause :: proc(rt: ^Runtime) -> Cause_Context {
	if rt.active_cause.id != 0 { return rt.active_cause }
	return rt.frame_cause
}

// trace_format formats transient trace/diagnostic text in the runtime's frame
// scratch arena instead of the application thread's ambient temporary
// allocator. Trace recording copies the text into persistent storage before
// returning; the scratch arena is reset at the next frame boundary.
trace_format :: proc(rt: ^Runtime, format: string, args: ..any) -> string {
	if rt == nil || rt.scratch_allocator.procedure == nil { return "" }
	return fmt.aprintf(format, ..args, allocator=rt.scratch_allocator)
}

trace_ring_store :: proc(rt: ^Runtime, entry: Trace_Event) {
	old := &rt.trace.events[rt.trace.next]
	if old.reason_owned && len(old.reason) > 0 { delete(old.reason, rt.persistent_allocator) }
	rt.trace.events[rt.trace.next] = entry
	rt.trace.next = (rt.trace.next + 1) % len(rt.trace.events)
	if rt.trace.count < len(rt.trace.events) {
		rt.trace.count += 1
	}
}

record_trace_with_cause :: proc(rt: ^Runtime, kind: Trace_Kind, node: Node_ID, reason: string, cause: Cause_Context) {
	rt.trace.sequence += 1
	entry := Trace_Event{
		sequence=rt.trace.sequence,
		kind=kind,
		cause_id=cause.id,
		cause_kind=cause.kind,
		action_id=cause.action_id,
		node=node,
		reason=owned_with_allocator(reason, rt.persistent_allocator),
		reason_owned=true,
	}
	trace_ring_store(rt, entry)
	frontier_note_trace(rt, cause, entry.sequence, kind)
}

record_trace :: proc(rt: ^Runtime, kind: Trace_Kind, node: Node_ID, reason: string) {
	record_trace_with_cause(rt, kind, node, reason, trace_current_cause(rt))
}

// High-frequency retained products can use an immutable literal reason
// without creating one heap string per update. The ring still bounds event
// storage; only the ownership policy differs for this process-lifetime text.
record_trace_literal :: proc(rt: ^Runtime, kind: Trace_Kind, node: Node_ID, reason: string) {
	record_trace_literal_with_cause(rt, kind, node, reason, trace_current_cause(rt))
}

record_trace_literal_with_cause :: proc(rt: ^Runtime, kind: Trace_Kind, node: Node_ID, reason: string, cause: Cause_Context) {
	rt.trace.sequence += 1
	entry := Trace_Event{
		sequence=rt.trace.sequence,
		kind=kind,
		cause_id=cause.id,
		cause_kind=cause.kind,
		action_id=cause.action_id,
		node=node,
		reason=reason,
		reason_owned=false,
	}
	trace_ring_store(rt, entry)
	frontier_note_trace(rt, cause, entry.sequence, kind)
}

record_trace_layout_invalidation :: proc(rt: ^Runtime, node: Node_ID, reason: Trace_Layout_Reason) {
	cause := trace_current_cause(rt)
	rt.trace.sequence += 1
	trace_ring_store(rt, Trace_Event{
		sequence=rt.trace.sequence,
		kind=.Invalidation,
		cause_id=cause.id,
		cause_kind=cause.kind,
		action_id=cause.action_id,
		node=node,
		layout_reason=reason,
	})
	frontier_note_trace(rt, cause, rt.trace.sequence, .Invalidation)
}

trace_layout_reason_format :: proc(reason: Trace_Layout_Reason, allocator: mem.Allocator) -> string {
	switch reason.kind {
	case .Start:
		return fmt.aprintf("layout invalidation starts on axes %v", reason.axes, allocator=allocator)
	case .Propagate:
		return fmt.aprintf("layout invalidation propagated from node %d on axes %v", reason.origin, reason.axes, allocator=allocator)
	case .Boundary_Stop:
		return fmt.aprintf("layout boundary stops axes %v; its requested outer dimensions are stable", reason.axes, allocator=allocator)
	case .Boundary_Contains:
		return fmt.aprintf("layout boundary contains axes %v; axes %v escape to ancestors", reason.axes, reason.remaining_axes, allocator=allocator)
	case .Boundary_Fit_Content:
		return fmt.aprintf("layout boundary cannot contain %v because that outer dimension uses FIT_CONTENT", reason.rejected_axis, allocator=allocator)
	case .None:
		return ""
	}
	return ""
}

trace_materialize_layout_reason :: proc(rt: ^Runtime, event: ^Trace_Event) {
	if rt == nil || event == nil || event.layout_reason.kind == .None { return }
	// The materialized reason is retained by the trace ring, so format it
	// directly into persistent storage in one allocation.
	reason := trace_layout_reason_format(event.layout_reason, rt.persistent_allocator)
	if len(reason) == 0 { return }
	event.reason = reason
	event.reason_owned = true
	event.layout_reason = {}
}

cause_begin :: proc(rt: ^Runtime, kind: Cause_Kind, reason: string, action_id: Action_ID = Action_ID(0)) -> Cause_Scope {
	previous := rt.active_cause
	cause_ctx := trace_current_cause(rt)
	if cause_ctx.id == 0 {
		rt.cause_sequence += 1
		if rt.cause_sequence == 0 { rt.cause_sequence = 1 }
		cause_ctx = Cause_Context{id=rt.cause_sequence, kind=kind, action_id=action_id}
		rt.active_cause = cause_ctx
		record_trace_with_cause(rt, .Cause, 0, reason, cause_ctx)
	} else {
		if cause_ctx.action_id == Action_ID(0) && action_id != Action_ID(0) { cause_ctx.action_id = action_id }
		rt.active_cause = cause_ctx
	}
	return Cause_Scope{previous=previous, cause=cause_ctx}
}

cause_resume :: proc(rt: ^Runtime, cause_ctx: Cause_Context) -> Cause_Scope {
	previous := rt.active_cause
	if cause_ctx.id != 0 { rt.active_cause = cause_ctx }
	return Cause_Scope{previous=previous, cause=cause_ctx}
}

cause_end :: proc(rt: ^Runtime, scope: Cause_Scope) {
	frontier_note_cause_end(rt, scope.cause)
	rt.active_cause = scope.previous
	if scope.clear_pointer_gesture { rt.pointer_gesture_cause = Cause_Context{} }
}

// pointer_cause_begin keeps a press/drag/release sequence under one cause ID.
// Uncaptured motion remains presentation-only and does not manufacture causes.
pointer_cause_begin :: proc(rt: ^Runtime, kind: Pointer_Kind) -> Cause_Scope {
	if kind == .Down {
		scope := cause_begin(rt, .Pointer, "pointer gesture")
		rt.pointer_gesture_cause = scope.cause
		return scope
	}
	if rt.pointer_gesture_cause.id != 0 {
		scope := cause_resume(rt, rt.pointer_gesture_cause)
		scope.clear_pointer_gesture = kind == .Up || kind == .Cancel
		return scope
	}
	if kind == .Move { return Cause_Scope{previous=rt.active_cause, cause=rt.active_cause} }
	return cause_begin(rt, .Pointer, "pointer gesture")
}

note_pending_work_cause :: proc(rt: ^Runtime, cause: Cause_Context) {
	if rt.frame_open { return }
	if !rt.pending_work_seen {
		rt.pending_work_seen = true
		rt.pending_work_cause = cause
		return
	}
	if rt.pending_work_mixed { return }
	if rt.pending_work_cause.id != cause.id {
		rt.pending_work_mixed = true
		rt.pending_work_cause = Cause_Context{}
	} else if cause.id != 0 && rt.pending_work_cause.action_id == Action_ID(0) {
		rt.pending_work_cause.action_id = cause.action_id
	}
}

// action_update publishes an application's current action metadata and state
// to this runtime. Action names are stable for an ID; labels and state may be
// refreshed explicitly. Strings are copied so callers may use temporary data.
action_update :: proc(rt: ^Runtime, descriptor: Action_Descriptor, state: Action_State) -> bool {
	if descriptor.id == Action_ID(0) || len(descriptor.name) == 0 || len(descriptor.label) == 0 { return false }
	for index := 0; index < len(rt.actions); index += 1 {
		entry := &rt.actions[index]
		if entry.descriptor.id != descriptor.id { continue }
		if entry.descriptor.name != descriptor.name { return false }
		if entry.descriptor.label != descriptor.label {
			label_copy := owned_with_allocator(descriptor.label, rt.persistent_allocator)
			if len(label_copy) == 0 { return false }
			if entry.label_owned && len(entry.descriptor.label) > 0 { delete(entry.descriptor.label, rt.persistent_allocator) }
			entry.descriptor.label = label_copy
			entry.label_owned = true
		}
		entry.state = state
		return true
	}
	name_copy := owned_with_allocator(descriptor.name, rt.persistent_allocator)
	label_copy := owned_with_allocator(descriptor.label, rt.persistent_allocator)
	if len(name_copy) == 0 || len(label_copy) == 0 {
		if len(name_copy) > 0 { delete(name_copy, rt.persistent_allocator) }
		if len(label_copy) > 0 { delete(label_copy, rt.persistent_allocator) }
		return false
	}
	append(&rt.actions, Action_Entry{
		descriptor=Action_Descriptor{id=descriptor.id, name=name_copy, label=label_copy},
		state=state,
		name_owned=true,
		label_owned=true,
	})
	return true
}

action_lookup :: proc(rt: ^Runtime, id: Action_ID) -> (descriptor: Action_Descriptor, state: Action_State, found: bool) {
	if id == Action_ID(0) { return }
	for entry in rt.actions {
		if entry.descriptor.id == id { return entry.descriptor, entry.state, true }
	}
	return
}

semantic_id_is_valid :: proc(id: Semantic_ID) -> bool {
	return id.namespace != 0
}

// semantic_focus_state reports the independent logical focus identity, its
// durable keyboard-focus owner, and the currently realized presentation node.
semantic_focus_state :: proc(rt: ^Runtime) -> Semantic_Focus_State {
	return rt.semantic_focus
}

semantic_focus_owner_needs_outline :: proc(rt: ^Runtime, owner: Node_ID) -> bool {
	if rt.focused != owner { return false }
	if rt.semantic_focus.owner != owner || rt.semantic_focus.realized_node == 0 { return true }

	realized, ok := rt.nodes[rt.semantic_focus.realized_node]
	return !ok || !realized.active || !semantic_node_within_owner(rt, realized.id, owner)
}

// semantic_focus_set changes the logical entity being operated on without
// changing keyboard focus or application selection. Bind that identity to a
// described node with semantic_bind; reconciliation then updates realized_node
// as the presentation appears and disappears.
semantic_focus_set :: proc(rt: ^Runtime, id: Semantic_ID, owner: Node_ID) -> bool {
	_ = restore_cancel_pending(rt, .Semantic_Focus, rt.semantic_focus.owner, .User_Interaction)
	if !semantic_id_is_valid(id) { return semantic_focus_clear(rt) }
	if rt.semantic_focus.id == id && rt.semantic_focus.owner == owner { return false }
	previous_owner := rt.semantic_focus.owner
	rt.semantic_focus.id = id
	rt.semantic_focus.owner = owner
	refresh_semantic_focus_realization(rt)
	if previous_owner != owner {
		invalidate_interaction_paint(rt, previous_owner, "semantic focus owner changed")
		invalidate_interaction_paint(rt, owner, "semantic focus owner changed")
	}
	record_trace(rt, .Focus, rt.semantic_focus.realized_node,
		trace_format(rt, "semantic focus set namespace=%d value=%d owner=%d", id.namespace, id.value, owner))
	return true
}

semantic_focus_clear :: proc(rt: ^Runtime) -> bool {
	_ = restore_cancel_pending(rt, .Semantic_Focus, rt.semantic_focus.owner, .User_Interaction)
	if rt.semantic_focus.id.namespace == 0 && rt.semantic_focus.owner == 0 && rt.semantic_focus.realized_node == 0 {
		return false
	}
	previous := rt.semantic_focus.id
	previous_owner := rt.semantic_focus.owner
	// Keep the prior realization until refresh can retire its visual state.
	// Clearing the whole struct first would lose the only node that needs its
	// semantic-active presentation flag cleared.
	rt.semantic_focus.id = Semantic_ID{}
	rt.semantic_focus.owner = 0
	refresh_semantic_focus_realization(rt)
	invalidate_interaction_paint(rt, previous_owner, "semantic focus cleared")
	record_trace(rt, .Focus, 0,
		trace_format(rt, "semantic focus cleared namespace=%d value=%d", previous.namespace, previous.value))
	return true
}

semantic_node_within_owner :: proc(rt: ^Runtime, id, owner: Node_ID) -> bool {
	if owner == 0 { return false }
	current := id
	for current != 0 {
		if current == owner { return true }
		node, ok := rt.nodes[current]
		if !ok { return false }
		current = node.parent
	}
	return false
}

semantic_active_update_node :: proc(rt: ^Runtime, id: Node_ID, active: bool) {
	if rt == nil || id == 0 { return }
	node, found := rt.nodes[id]
	if !found { return }
	rt.stats.semantic_active_update_visits += 1
	if node.semantic_active == active { return }
	node.semantic_active = active
	invalidate_interaction_paint(rt, id, "semantic focus presentation changed")
}

refresh_semantic_focus_realization :: proc(rt: ^Runtime) {
	previous := rt.semantic_focus.realized_node
	next := Node_ID(0)
	if semantic_id_is_valid(rt.semantic_focus.id) {
		for id in rt.order {
			rt.stats.semantic_focus_search_visits += 1
			node, ok := rt.nodes[id]
			if !ok || !node.active || !node.present || node.semantic_id != rt.semantic_focus.id { continue }
			if semantic_node_within_owner(rt, id, rt.semantic_focus.owner) {
				next = id
				break
			}
		}
	}
	if previous != next { semantic_active_update_node(rt, previous, false) }
	if next != 0 { semantic_active_update_node(rt, next, true) }
	rt.semantic_focus.realized_node = next
	if previous != next {
		invalidate_interaction_paint(rt, rt.semantic_focus.owner, "semantic focus realization changed")
		if next == 0 && semantic_id_is_valid(rt.semantic_focus.id) {
			record_trace(rt, .Focus, 0, "semantic focus has no realized presentation")
		} else if next != 0 {
			record_trace(rt, .Focus, next, "semantic focus presentation realized")
		}
	}
	state := &rt.semantic_focus_restore
	if restore_outcome_pending(state.outcome) && state.control == .Semantic_Focus && state.semantic_id == rt.semantic_focus.id {
		if next != 0 && semantic_node_within_owner(rt, next, rt.semantic_focus.owner) {
			state.resolved = {}
			state.realized_node = next
			restore_set_outcome(rt, rt.semantic_focus.owner, state, .Applied, .Resolved)
		} else {
			reason := Restore_Reason.Awaiting_Layout
			if rt.semantic_focus.owner == 0 { reason = .Owner_Unavailable }
			for id in rt.order {
				if node, ok := rt.nodes[id]; ok && node.active && node.present && node.semantic_id == state.semantic_id {
					if !semantic_node_within_owner(rt, id, rt.semantic_focus.owner) {
						reason = .Owner_Mismatch
						break
					}
				}
			}
			if state.outcome != .Deferred || state.reason != reason {
				restore_set_outcome(rt, rt.semantic_focus.owner, state, .Deferred, reason)
			}
		}
	}
}

trace_action :: proc(rt: ^Runtime, action_id: Action_ID, label: string) {
	cause_ctx := trace_current_cause(rt)
	scope: Cause_Scope
	if cause_ctx.id == 0 {
		scope = cause_begin(rt, .Application, "application action")
		cause_ctx = scope.cause
	}
	cause_ctx.action_id = action_id
	if rt.active_cause.id == cause_ctx.id { rt.active_cause.action_id = action_id }
	if rt.frame_cause.id == cause_ctx.id { rt.frame_cause.action_id = action_id }
	if rt.pending_work_cause.id == cause_ctx.id { rt.pending_work_cause.action_id = action_id }
	if rt.pointer_gesture_cause.id == cause_ctx.id { rt.pointer_gesture_cause.action_id = action_id }
	record_trace_with_cause(rt, .Action, 0, label, cause_ctx)
	if scope.cause.id != 0 { cause_end(rt, scope) }
}

trace_mutation :: proc(rt: ^Runtime, reason: string) {
	cause_ctx := trace_current_cause(rt)
	scope: Cause_Scope
	if cause_ctx.id == 0 {
		scope = cause_begin(rt, .Application, reason)
		cause_ctx = scope.cause
	}
	record_trace_with_cause(rt, .Mutation, 0, reason, cause_ctx)
	if scope.cause.id != 0 { cause_end(rt, scope) }
}

// invalidate_root asks for a description because application state changed.
// Outside a description it also tells the host to describe the application's
// other windows, which may show the same state. See window_updates.odin.
invalidate_root :: proc(rt: ^Runtime, reason := "explicit root invalidation") {
	if !rt.frame_open { application_change_note(rt) }
	invalidate_window(rt, reason)
}

// invalidate_window asks for a description of this window alone, for a cause no
// other window can show: its size, focus, or the runtime's own bookkeeping.
invalidate_window :: proc(rt: ^Runtime, reason := "explicit window invalidation") {
	rt.invalidated = true
	when APP_MUTATION_DIAGNOSTICS_ENABLED {
		application_mutation_note_request(rt, .Description)
	}
	cause_ctx := trace_current_cause(rt)
	scope: Cause_Scope
	if cause_ctx.id == 0 {
		scope = cause_begin(rt, .Application, reason)
		cause_ctx = scope.cause
	}
	if len(rt.last_invalidation_reason) > 0 { delete(rt.last_invalidation_reason, rt.persistent_allocator) }
	rt.last_invalidation_reason = owned(reason, rt.persistent_allocator)
	record_trace_with_cause(rt, .Invalidation, 0, reason, cause_ctx)
	frontier_note_root(rt, cause_ctx)
	note_pending_work_cause(rt, cause_ctx)
	if scope.cause.id != 0 { cause_end(rt, scope) }
}

// request_presentation wakes the retained presentation path without making
// the application re-emit its description. It is intended for hover, focus,
// caret, selection, and other interaction-only visual changes.
request_presentation :: proc(rt: ^Runtime, reason := "retained presentation changed") {
	rt.presentation_pending = true
	presentation_outputs_mark_all_dirty(rt)
	when APP_MUTATION_DIAGNOSTICS_ENABLED {
		application_mutation_note_request(rt, .Presentation)
	}
	record_trace(rt, .Invalidation, 0, reason)
	note_pending_work_cause(rt, trace_current_cause(rt))
}

@(private)
request_presentation_for_node :: proc(rt: ^Runtime, id: Node_ID, reason: string) {
	rt.presentation_pending = true
	presentation_output_mark_node_dirty(rt, id)
	when APP_MUTATION_DIAGNOSTICS_ENABLED {
		application_mutation_note_request(rt, .Presentation)
	}
	record_trace(rt, .Invalidation, id, reason)
	note_pending_work_cause(rt, trace_current_cause(rt))
}

advance_presentation_revision :: proc(rt: ^Runtime) {
	rt.presentation_revision += 1
	if rt.presentation_revision == 0 {
		// Keep zero available as the initial generation and force a pending
		// acknowledgement after the practically unreachable u64 wraparound.
		rt.presentation_revision = 1
		rt.submitted_revision = 0
	}
	presentation_outputs_publish_dirty(rt, rt.presentation_revision)
	if len(rt.presentation_outputs) > 0 { presentation_outputs_refresh_aggregate(rt) }
}

presentation_needs_frame :: proc(rt: ^Runtime) -> bool {
	return rt.presentation_pending
}

frame_needs_submission :: proc(rt: ^Runtime) -> bool {
	if presentation_outputs_are_active(rt) {
		for output in rt.presentation_outputs {
			if output.root != 0 && output.visible && output.pending && !output.dirty &&
				output.revision != output.acknowledged_revision {
				return true
			}
		}
		return false
	}
	return rt.presentation_revision != rt.submitted_revision || rt.surface_frame_pending
}

note_submission_cause :: proc(rt: ^Runtime, cause: Cause_Context) {
	if !rt.submission_cause_seen {
		rt.submission_cause_seen = true
		rt.submission_cause = cause
		return
	}
	if rt.submission_cause_mixed { return }
	if rt.submission_cause.id != cause.id {
		rt.submission_cause = Cause_Context{}
		rt.submission_cause_mixed = true
	} else if cause.id != 0 && rt.submission_cause.action_id == Action_ID(0) {
		rt.submission_cause.action_id = cause.action_id
	}
}

// frame_submission_succeeded is the native-host acknowledgement boundary.
// It must be called only after the command buffer has been submitted
// successfully. In particular, a nil swapchain texture is not an
// acknowledgement: the revision remains pending so the host can retry.
frame_submission_succeeded :: proc(rt: ^Runtime) {
	presentation_note_submitted(rt)
	if presentation_outputs_are_active(rt) {
		for i in 0..<len(rt.presentation_outputs) {
			output := &rt.presentation_outputs[i]
			if output.root != 0 && output.visible && output.pending && !output.dirty &&
				output.revision != output.acknowledged_revision {
				output.acknowledged_revision = output.revision
				output.pending = false
			}
		}
		presentation_outputs_refresh_aggregate(rt, completed_submission=true)
		return
	}
	rt.submitted_revision = rt.presentation_revision
	if rt.motion_frame_pending {
		if diagnostics := rt.motion_diagnostics; diagnostics != nil {
			diagnostics.stats.presentation_submissions += 1
		}
		rt.motion_frame_pending = false
	}
	cause := rt.submission_cause if !rt.submission_cause_mixed else Cause_Context{}
	record_trace_with_cause(rt, .Submit, 0, "GPU frame submission acknowledged", cause)
	rt.submission_cause = Cause_Context{}
	rt.submission_cause_seen = false
	rt.submission_cause_mixed = false
}

presentation_frame_consumed :: proc(rt: ^Runtime) {
	// Keep the existing API as a compatibility spelling for hosts that used it
	// as their post-submit acknowledgement. New hosts should call the more
	// explicit frame_submission_succeeded procedure.
	rt.presentation_pending = false
	frame_submission_succeeded(rt)
}

// Region_Index_Entry is the maintained public-key -> live region-node index.
// The map key and label are the same persistent-owned string; the entry owns
// it (and its node list) so retirement can release both when the last instance
// under that key leaves.
Region_Index_Entry :: struct {
	label: string,
	nodes: [dynamic]Node_ID,
}

// region_index_add records id under key. It is idempotent and owns a persistent
// copy of the key so the index never borrows application strings.
@(private)
region_index_add :: proc(rt: ^Runtime, id: Node_ID, key: string) {
	if id == 0 { return }
	entry, exists := rt.region_nodes[key]
	if !exists {
		owned_key := owned(key, rt.persistent_allocator)
		entry = Region_Index_Entry{
			label = owned_key,
			nodes = make([dynamic]Node_ID, 0, allocator=rt.persistent_allocator),
		}
		rt.region_nodes[owned_key] = entry
	}
	for existing in entry.nodes {
		if existing == id { return }
	}
	append(&entry.nodes, id)
	rt.region_nodes[key] = entry
}

// region_index_remove drops id from key's list. The key string and list are
// released with the last entry so the index tracks live regions, not history.
@(private)
region_index_remove :: proc(rt: ^Runtime, id: Node_ID, key: string) {
	entry, exists := rt.region_nodes[key]
	if !exists { return }
	index := -1
	for existing, i in entry.nodes {
		if existing == id { index = i; break }
	}
	if index < 0 { return }
	ordered_remove(&entry.nodes, index)
	if len(entry.nodes) == 0 {
		label := entry.label
		delete(entry.nodes)
		delete_key(&rt.region_nodes, key)
		if len(label) > 0 { delete(label, rt.persistent_allocator) }
	} else {
		rt.region_nodes[key] = entry
	}
}

// region_index_is_consistent cross-checks the index against a linear scan of
// retained region nodes. This is a bounded test/dev helper; it is deliberately
// not part of the invalidation path.
@(private)
region_index_is_consistent :: proc(rt: ^Runtime) -> bool {
	// Every live region appears exactly once under its label.
	for id, node in rt.nodes {
		if node == nil || !node.active || !node.region { continue }
		entry, found := rt.region_nodes[node.label]
		if !found { return false }
		matches := 0
		for listed in entry.nodes {
			if listed == id { matches += 1 }
		}
		if matches != 1 { return false }
	}
	// Every entry points at live matching region nodes, once each.
	for key, entry in rt.region_nodes {
		if len(entry.nodes) == 0 || entry.label != key { return false }
		for id, index in entry.nodes {
			node, found := rt.nodes[id]
			if !found || node == nil || !node.active || !node.region || node.label != key { return false }
			for previous in entry.nodes[:index] {
				if previous == id { return false }
			}
		}
	}
	return true
}

invalidate_region :: proc(rt: ^Runtime, key: string, revision: u64, reason := "explicit region invalidation") {
	// Region keys are the public invalidation handle. Resolve only live regions
	// with that label; silently accepting a typo would make the requested cache
	// invalidation indistinguishable from a successful one. The maintained
	// index makes this O(instances of key), not O(retained nodes); the filters
	// keep the result identical to a linear scan even if an entry is stale.
	entry, indexed := rt.region_nodes[key]
	match_count := 0
	subscribers: [FRONTIER_SUBSCRIBER_LIMIT]Node_ID
	if indexed {
		for id in entry.nodes {
			node, found := rt.nodes[id]
			if found && node != nil && node.active && node.region && node.label == key {
				if match_count < FRONTIER_SUBSCRIBER_LIMIT { subscribers[match_count] = id }
				match_count += 1
			}
		}
	}
	if match_count == 0 {
		append_diagnostic(rt, trace_format(rt, "invalidate_region could not find a live region named %q at revision %d.\nSuggestion: call it with the same key used by region_begin, after that region has been described at least once.", key, revision))
		return
	}
	if !rt.frame_open { application_change_note(rt) }
	// A local region key can intentionally occur under several keyed component
	// scopes. In that case this API invalidates every matching instance, but the
	// requested revision must remain monotonic for every one of them.
	if indexed {
		for id in entry.nodes {
			node, found := rt.nodes[id]
			if !found || node == nil || !node.active || !node.region || node.label != key { continue }
			if revision < node.region_revision {
				append_diagnostic(rt, trace_format(rt, "invalidate_region revision regressed for %q.\n  retained region: %s:%d:%d component=%q scope=%q revision=%d\n  requested revision: %d\nSuggestion: keep region revisions monotonic; increment the application's revision when its logical output changes.", key, node.site.file, node.site.line, node.site.column, node.site.component, node.identity_key, node.region_revision, revision))
				return
			}
		}
		for id in entry.nodes {
			node, found := rt.nodes[id]
			if !found || node == nil || !node.active || !node.region || node.label != key { continue }
			// Mark the region's high-water revision before the next build and clear
			// its cache marker. region_begin will therefore reject a stale revision
			// and rebuild when the application supplies the requested revision.
			node.region_revision = revision
			node.region_cached = false
		}
	}
	rt.invalidated = true
	when APP_MUTATION_DIAGNOSTICS_ENABLED {
		application_mutation_note_request(rt, .Description)
	}
	cause_ctx := trace_current_cause(rt)
	scope: Cause_Scope
	if cause_ctx.id == 0 {
		scope = cause_begin(rt, .Application, reason)
		cause_ctx = scope.cause
	}
	if len(rt.last_invalidation_reason) > 0 { delete(rt.last_invalidation_reason, rt.persistent_allocator) }
	rt.last_invalidation_reason = fmt.aprintf("region %s revision %d: %s", key, revision, reason, allocator=rt.persistent_allocator)
	record_trace_with_cause(rt, .Invalidation, 0, rt.last_invalidation_reason, cause_ctx)
	frontier_note_region(rt, cause_ctx, key, revision, subscribers[:min(match_count, FRONTIER_SUBSCRIBER_LIMIT)])
	note_pending_work_cause(rt, cause_ctx)
	if scope.cause.id != 0 { cause_end(rt, scope) }
}

// style_environment_reset restores the environment every description starts from.
@(private)
style_environment_reset :: proc(rt: ^Runtime) {
	rt.style_environment = DEFAULT_STYLE_ENVIRONMENT
	rt.style_environment.text_scale = rt.root_text_scale
	rt.style_environment.accessibility = rt.root_accessibility_appearance
	rt.style_environment.accessibility_set = true
}

begin_frame :: proc(rt: ^Runtime) -> (ui: UI, should_build: bool) {
	ui = UI{runtime = rt}
	if !rt.invalidated {
		rt.stats.idle_frames += 1
		return ui, false
	}
	if rt.pending_work_seen {
		rt.frame_cause = rt.pending_work_cause if !rt.pending_work_mixed else Cause_Context{}
	} else {
		rt.frame_cause = Cause_Context{}
	}
	rt.pending_work_cause = Cause_Context{}
	rt.pending_work_seen = false
	rt.pending_work_mixed = false
	// Scratch reset is performed after the previous frame has closed; keep the
	// first frame path minimal while the arena is still empty.
	runtime_scratch_reset(rt)
	// Consume the invalidation that requested this description now. Any
	// invalidate_root call made while the application is describing the frame
	// then represents new work and must remain pending after reconciliation.
	rt.invalidated = false
	rt.frame_open = true
	rt.description_owns_text = false
	carry := description_begin(rt)
	region_input_begin(rt)
	// A lighting declaration belongs to one application description. A frame
	// that does not re-declare it keeps the last painted pixels; the marker is
	// removed by the next paint stage.
	rt.lighting_declared = false
	gpu_surface_drawing_recorder_reset(rt)
	rt.context_menu.described = false
	layout_percent_width_pending_clear(rt)
	clear(&rt.pending_scroll_focus_visuals)
	clear(&rt.pending_list_currents)
	pending_buffer_begin_description(rt)
	described_focus_begin(rt)
	if !carry {
		clear(&rt.motion_intent_requests)
		clear(&rt.motion_intent_request_indices)
		clear(&rt.scroll_visibility_requests)
		clear(&rt.modal_initial_focus_requests)
	}
	clear(&rt.semantic_collection_touched)
	clear(&rt.pending_interaction_scopes)
	clear(&rt.seen)
	clear(&rt.identity_scopes)
	clear(&rt.grid_pending_scopes)
	clear(&rt.stack)
	clear(&rt.identity_stack)
	clear(&rt.identity_labels)
	clear(&rt.identity_key_u64)
	clear(&rt.identity_key_numeric)
	clear(&rt.identity_key_kind)
	clear(&rt.identity_key_pair)
	style_environment_reset(rt)
	clear(&rt.style_scope_stack)
	rt.pending_root = 0
	rt.application_style_scope = {}
	clear(&rt.adaptive_description_scopes)
	// Interaction invalidation may have queued a retained node before the
	// next frame begins. update_paint clears the queue after consuming it;
	// clearing it here would discard focus/caret/selection repaint requests.
	rt.description_mark = perf_mark_begin()
	rt.description_timing = true
	rt.stats.frames_built += 1
	return ui, true
}

// begin_presentation_frame opens a retained-only frame. It never clears or
// reconstructs pending application descriptions, so end_presentation_frame
// cannot accidentally retire the tree. Hosts may use this when an interaction
// update needs paint/composition work but no application callback is needed.
begin_presentation_frame :: proc(rt: ^Runtime) -> (ui: UI, ready: bool) {
	ui = UI{runtime = rt}
	if rt.invalidated || !rt.presentation_pending || rt.frame_open {
		return ui, false
	}
	if rt.pending_work_seen {
		rt.frame_cause = rt.pending_work_cause if !rt.pending_work_mixed else Cause_Context{}
	} else {
		rt.frame_cause = Cause_Context{}
	}
	rt.pending_work_cause = Cause_Context{}
	rt.pending_work_seen = false
	rt.pending_work_mixed = false
	runtime_scratch_reset(rt)
	rt.frame_open = true
	rt.description_mark = perf_mark_begin()
	rt.description_timing = true
	return ui, true
}


// Pending-buffer retention (#260 memory pilot). The buffer keeps its capacity
// between descriptions so a steady tree appends without reallocating, but
// doubling growth leaves up to half of that capacity unused, and a tree that
// shrinks never released it. Over a window of described frames this records
// the largest description; when the retained capacity exceeds that peak plus
// one eighth by more than a quarter, the empty buffer is replaced with one
// sized to the peak plus one eighth. Growth within a frame is unchanged, and a
// tree that alternates between sizes keeps its larger capacity.
PENDING_RETENTION_WINDOW_FRAMES :: 8
PENDING_RETENTION_MIN_CAPACITY :: 64

pending_buffer_begin_description :: proc(rt: ^Runtime) {
	previous := len(rt.pending)
	clear(&rt.pending)
	if previous > rt.pending_retention_peak { rt.pending_retention_peak = previous }
	rt.pending_retention_frames += 1
	if rt.pending_retention_frames < PENDING_RETENTION_WINDOW_FRAMES { return }
	target := max(rt.pending_retention_peak + rt.pending_retention_peak/8, PENDING_RETENTION_MIN_CAPACITY)
	rt.pending_retention_peak = 0
	rt.pending_retention_frames = 0
	if cap(rt.pending) <= target + target/4 { return }
	// Release the old buffer before allocating its replacement so a trim never
	// raises the peak; the buffer is empty, so nothing is copied.
	delete(rt.pending)
	err: mem.Allocator_Error
	rt.pending, err = make([dynamic]Pending_Item, 0, target, allocator=rt.persistent_allocator)
	if err != nil { rt.pending = make([dynamic]Pending_Item, 0, allocator=rt.persistent_allocator) }
	rt.stats.pending_buffer_trims += 1
}
