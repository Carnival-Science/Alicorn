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
}

// current_row is the value to pass as a virtual list's `current`. The list
// scrolls just far enough to show the row when the row changes or query does,
// and when the list is first described. Between those the person may scroll away.
//
// query is the text the rows were filtered by, if any: a new search shows its
// current row even when that is the same index as before. A negative row names
// no row.
current_row :: proc(row: int, query := "") -> Virtual_List_Current {
	return {row=row, query=hash_string(query), set=true}
}

// What a list last showed. viewport is the height that was used, so a row in
// view stays in view when the list changes size.
@(private)
Virtual_List_Current_State :: struct {
	current:  Virtual_List_Current,
	viewport: f32,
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
	if known && last.current == next {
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
