package alicorn

// A virtual list describes only the rows in view, so a row the keyboard moves to
// may not exist yet. Every application with such a list had to save the list's
// node, and scroll it by hand each time the row, the search text or the size of
// the list changed. Forgetting one left Enter acting on a row nobody could see.
//
// The list does it instead when it is told its current row.

// Virtual_List_Current names the row the person is on. The zero value names none.
Virtual_List_Current :: struct {
	row:   int,
	query: u64,
	set:   bool,
	field: Node_ID,
}

// current_row is the value to pass as a virtual list's `current`. The list
// scrolls just far enough to show the row when the row changes or query does,
// and when the list is first described. Between those the person may scroll away.
//
// query is the text the rows were filtered by, if any: a new search shows its
// current row even when that is the same index as before. A negative row names
// no row.
//
// field is the text field that keeps the keyboard while the person moves through
// the rows. Assistive technology is then told which row the field is pointing at.
current_row :: proc(row: int, query := "", field: Node_ID = 0) -> Virtual_List_Current {
	return {row=row, query=hash_string(query), set=true, field=field}
}

// What a list last showed. viewport is the height that was used, so a row in
// view stays in view when the list changes size. content and first locate the
// described rows.
@(private)
Virtual_List_Current_State :: struct {
	current:  Virtual_List_Current,
	viewport: f32,
	content:  Node_ID,
	first:    int,
}

@(private)
virtual_list_offset_showing :: proc(offset, viewport, row_height: f32, row: int) -> f32 {
	top := f32(row)*row_height
	bottom := top+row_height
	if top < offset { return top }
	if bottom > offset+viewport { return bottom-viewport }
	return offset
}

// virtual_list_current_apply moves the region just begun, before its rows are
// chosen, so the first description already contains the current row. What was
// shown is recorded with the description and kept only if that is reconciled.
@(private)
virtual_list_current_apply :: proc(
	rt: ^Runtime, scroll: ^Scroll_Region_Handle, current: Virtual_List_Current,
	item_count: int, row_height: f32, restoring: bool,
) {
	if !current.set { return }
	if !rt.list_currents_initialized {
		rt.list_currents = make(map[Node_ID]Virtual_List_Current_State, allocator=rt.persistent_allocator)
		rt.pending_list_currents = make(map[Node_ID]Virtual_List_Current_State, allocator=rt.persistent_allocator)
		rt.field_rows = make(map[Semantic_ID]Semantic_ID, allocator=rt.persistent_allocator)
		rt.list_currents_initialized = true
	}
	next := current
	// A row that has not arrived yet is shown when it does.
	if next.row < 0 || next.row >= item_count { next.row = -1 }
	last, known := rt.list_currents[scroll.id]
	rt.pending_list_currents[scroll.id] = {current=next, viewport=scroll.viewport_height}
	if next.row < 0 || scroll.viewport_height <= 0 { return }

	// A saved scroll position wins over the row a list opens with.
	if !known && restoring { return }
	if known && last.current.row == next.row && last.current.query == next.query {
		if last.viewport == scroll.viewport_height { return }
		// Resized. Follow the row only if the person had not scrolled away from it.
		if virtual_list_offset_showing(scroll.offset_y, last.viewport, row_height, next.row) != scroll.offset_y { return }
	}
	offset := virtual_list_offset_showing(scroll.offset_y, scroll.viewport_height, row_height, next.row)
	offset = clampf(offset, 0, maxf(f32(item_count)*row_height-scroll.viewport_height, 0))
	if offset == scroll.offset_y { return }
	if known { _ = restore_cancel_pending(rt, .Scroll, scroll.id, .User_Interaction) }
	scroll.offset_y = offset
	last_pending := len(rt.pending)-1
	if last_pending >= 0 && rt.pending[last_pending].kind == .Description && rt.pending[last_pending].description.id == scroll.id {
		rt.pending[last_pending].description.scroll_offset_y = offset
		rt.pending[last_pending].description.layout_scroll_offset_y = offset
	}
}

// virtual_list_current_commit keeps what the reconciled description showed. A
// list described without a current row forgets the one it had; a list inside a
// reused region is not described and keeps it.
@(private)
virtual_list_current_commit :: proc(rt: ^Runtime, id: Node_ID) {
	if !rt.list_currents_initialized { return }
	if state, described := rt.pending_list_currents[id]; described {
		rt.list_currents[id] = state
	} else {
		delete_key(&rt.list_currents, id)
	}
}

// virtual_list_current_rows_described records where the current row will be found
// once this description is reconciled.
@(private)
virtual_list_current_rows_described :: proc(rt: ^Runtime, scroll, content: Node_ID, first: int) {
	if state, described := &rt.pending_list_currents[scroll]; described {
		state.content = content
		state.first = first
	}
}

// virtual_list_current_row_semantic names the current row as assistive technology
// knows it: the row itself, or the first control inside a row that is only layout.
// A row scrolled out of view is not described, so it has no name.
@(private)
virtual_list_current_row_semantic :: proc(rt: ^Runtime, state: Virtual_List_Current_State) -> Semantic_ID {
	content, found := rt.nodes[state.content]
	if !found || state.current.row < state.first { return {} }
	index := state.first
	for child_id in content.children {
		child, child_found := rt.nodes[child_id]
		// A menu or badge described beside a row is not a row.
		if !child_found || child.kind == .Context_Menu_Overlay || positioned_placement_is_valid(child.placement) { continue }
		if index == state.current.row { return semantic_first_in_subtree(rt, child) }
		index += 1
	}
	return {}
}

@(private)
semantic_first_in_subtree :: proc(rt: ^Runtime, node: ^Node) -> Semantic_ID {
	if entity, found := &rt.semantic_entities[node.semantic_id]; found && entity.node.visual_node == node.id { return node.semantic_id }
	for child_id in node.children {
		child, found := rt.nodes[child_id]
		if !found { continue }
		if id := semantic_first_in_subtree(rt, child); semantic_id_is_valid(id) { return id }
	}
	return {}
}

// virtual_list_field_rows_resolve publishes which row each field points at, as the
// field's current_id. It runs before every semantic commit, because the field, the
// list and the row can each change or disappear without the others.
@(private)
virtual_list_field_rows_resolve :: proc(rt: ^Runtime) {
	if !rt.list_currents_initialized { return }
	next := make(map[Semantic_ID]Semantic_ID, allocator=rt.scratch_allocator)
	defer delete(next)
	for _, state in rt.list_currents {
		if state.current.field == 0 || state.current.row < 0 { continue }
		field, found := rt.nodes[state.current.field]
		if !found { continue }
		entity, published := &rt.semantic_entities[field.semantic_id]
		if !published || entity.node.visual_node != field.id || !semantic_text_owner_role_is_valid(entity.node.role) { continue }
		row := virtual_list_current_row_semantic(rt, state)
		if !semantic_id_is_valid(row) { continue }
		// Two lists claiming one field is a mistake; the earlier row wins every time.
		if other, claimed := next[field.semantic_id]; claimed &&
		   rt.semantic_entities[other].node.tree_order <= rt.semantic_entities[row].node.tree_order { continue }
		next[field.semantic_id] = row
	}
	for field in rt.field_rows { if field not_in next { virtual_list_field_row_set(rt, field, {}) } }
	for field, row in next { virtual_list_field_row_set(rt, field, row) }
	clear(&rt.field_rows)
	for field, row in next { rt.field_rows[field] = row }
}

@(private)
virtual_list_field_row_set :: proc(rt: ^Runtime, field, row: Semantic_ID) {
	entity, found := &rt.semantic_entities[field]
	if !found || entity.node.current_id == row { return }
	entity.node.current_id = row
	rt.semantic_pending_changed[field] = true
	rt.stats.semantic_entities_resolved += 1
}
