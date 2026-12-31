package alicorn

// Input reaches the application when its control is described. A reused region
// describes nothing, so a region is not reused while a control inside it has
// input waiting: begin_frame finds those regions, from each waiting control up
// through every enclosing region, and region_begin describes them. Regions
// without waiting input are skipped as before.
//
// The revision does not move. It is still the application's promise about the
// region's output, and a handler that changes that output still advances it.

// region_input_begin runs in begin_frame. It reads only input that is waiting,
// so a description that follows none does no per-region work.
@(private)
region_input_begin :: proc(rt: ^Runtime) {
	clear(&rt.regions_awaiting_input)
	if len(rt.region_nodes) == 0 {
		clear(&rt.staged_controls)
		rt.select.popup_trigger = 0
		return
	}
	// Buttons, checkboxes and Select triggers, however they were pressed.
	region_input_mark(rt, rt.activation_node)
	region_input_mark(rt, rt.file_drag.ended)
	// Slider values from the pointer, the keyboard or an accessibility action.
	kept := 0
	for id in rt.staged_controls {
		node, found := rt.nodes[id]
		if !found || !node.control_pending { continue }
		region_input_mark(rt, id)
		rt.staged_controls[kept] = id
		kept += 1
	}
	resize(&rt.staged_controls, kept)
	// Controlled text fields.
	for id, state in rt.controlled_text_fields {
		if state.submit_pending || state.edit_revision > state.seen_edit_revision { region_input_mark(rt, id) }
	}
	// Interaction scopes.
	for record in rt.interaction_events { region_input_mark(rt, record.owner) }
	for record in rt.interaction_semantic_actions { region_input_mark(rt, record.owner) }
	for request in rt.canvas_requests { region_input_mark(rt, request.node) }
	// Select. Its popup is built from the options its trigger is described with,
	// so the trigger is described while the popup is open and once after.
	select := &rt.select
	if select.changed_pending { region_input_mark(rt, select.changed_trigger) }
	if select.expand_pending {
		if entity, found := rt.semantic_entities[select.pending_expand_id]; found {
			region_input_mark(rt, entity.node.visual_node)
		}
	}
	region_input_mark(rt, select.popup_trigger)
	select.popup_was_open = select_open_owned(rt, select)
}

// region_input_end runs when a description was laid out.
@(private)
region_input_end :: proc(rt: ^Runtime) {
	select := &rt.select
	if !select.popup_was_open && !select_open_owned(rt, select) { select.popup_trigger = 0 }
}

@(private="file")
region_input_mark :: proc(rt: ^Runtime, control: Node_ID) {
	for id := control; id != 0; {
		node, found := rt.nodes[id]
		if !found || node == nil { return }
		if node.region { rt.regions_awaiting_input[id] = true }
		id = node.parent
	}
}

@(private)
region_input_waits :: proc(rt: ^Runtime, id: Node_ID) -> bool {
	if len(rt.regions_awaiting_input) == 0 || id not_in rt.regions_awaiting_input { return false }
	record_trace(rt, .Reconcile, id, "region described because a control inside it has input waiting")
	return true
}

// region_input_keep_scopes carries the interaction scopes of reused regions into
// the set about to be published. Nothing registered them again, because nothing
// inside those regions was described. Published order decides which modal scope is
// on top, so each keeps its place among the scopes that were registered again.
@(private)
region_input_keep_scopes :: proc(rt: ^Runtime) {
	kept := 0
	for scope in rt.interaction_scopes { if region_input_scope_reused(rt, scope.owner) { kept += 1 } }
	if kept == 0 { return }
	registered := make([]Retained_Interaction_Scope, len(rt.pending_interaction_scopes), allocator=rt.scratch_allocator)
	copy(registered, rt.pending_interaction_scopes[:])
	clear(&rt.pending_interaction_scopes)
	next := 0
	for scope in rt.interaction_scopes {
		if region_input_scope_reused(rt, scope.owner) {
			append(&rt.pending_interaction_scopes, scope)
			continue
		}
		for index in next..<len(registered) {
			if registered[index].owner != scope.owner { continue }
			append(&rt.pending_interaction_scopes, ..registered[next:index+1])
			next = index+1
			break
		}
	}
	append(&rt.pending_interaction_scopes, ..registered[next:])
}

// A retained owner that this description did not name is inside a reused region.
@(private="file")
region_input_scope_reused :: proc(rt: ^Runtime, owner: Node_ID) -> bool {
	if _, described := rt.seen[owner]; described { return false }
	node, found := rt.nodes[owner]
	return found && node != nil && node.active
}
