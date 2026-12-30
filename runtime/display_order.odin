package alicorn

// A pure permutation preserves the cached products of each subtree. Move
// both mirrors together before layout queues any changed geometry. Never
// infer subtree lengths from the next sibling (it may have no commands).
Display_Sibling_Run :: struct { start, count: int }

display_collect_run :: proc(rt: ^Runtime, id: Node_ID, first, cursor, remaining: ^int) -> bool {
	if remaining^ <= 0 { return false }
	remaining^ -= 1
	node, ok := rt.nodes[id]
	if !ok || !node.active || !node.present || node.kind == .Scroll_Region ||
		!visual_part_is_visible(rt, id) { return false }
	if len(node.paint) > 0 {
		if cursor^ < 0 { cursor^ = node.display_index; first^ = cursor^ }
		if cursor^ < 0 || cursor^ != node.display_index ||
			cursor^+len(node.paint) > len(rt.display_target) { return false }
		for _ in node.paint {
			if rt.display_target[cursor^].owner != id || rt.display[cursor^].owner != id { return false }
			cursor^ += 1
		}
	} else if node.display_index >= 0 { return false }
	for child in node.children {
		if !display_collect_run(rt, child, first, cursor, remaining) { return false }
	}
	return true
}

display_permute_siblings :: proc(rt: ^Runtime, old, next: []Node_ID) -> bool {
	when #config(ALICORN_FORCE_FULL_DISPLAY, false) { return false }
	if len(old) != len(next) || len(rt.display) != len(rt.display_target) ||
		rt.lighting_marker_present || rt.transient_overlay_kind != .None || rt.drag.phase == .Dragging ||
		motion_exits_active(rt) { return false }
	lo, hi := 0, len(old)
	for lo < hi && old[lo] == next[lo] { lo += 1 }
	for hi > lo && old[hi-1] == next[hi-1] { hi -= 1 }
	if hi-lo > SPARSE_DISPLAY_TAIL_COMMAND_FLOOR { return false }
	runs := make(map[Node_ID]Display_Sibling_Run, allocator=rt.scratch_allocator)
	defer delete(runs)
	cursor, remaining := -1, SPARSE_DISPLAY_TAIL_COMMAND_FLOOR
	first := -1
	for id in old[lo:hi] {
		start := cursor
		if !display_collect_run(rt, id, &first, &cursor, &remaining) { return false }
		if start < 0 { start = first }
		if first >= 0 && cursor-first > SPARSE_DISPLAY_TAIL_COMMAND_FLOOR { return false }
		runs[id] = {start, cursor-start}
	}
	for id in next[lo:hi] {
		if _, ok := runs[id]; !ok { return false }
	}
	if first < 0 { return true }
	buffer := make([]Paint_Command, cursor-first, rt.scratch_allocator)
	defer delete(buffer, rt.scratch_allocator)
	for commands in ([2][]Paint_Command{rt.display_target[:], rt.display[:]}) {
		copy(buffer, commands[first:cursor])
		write := first
		for id in next[lo:hi] {
			run := runs[id]
			if run.count == 0 { continue }
			offset := run.start-first
			copy(commands[write:write+run.count], buffer[offset:offset+run.count])
			write += run.count
		}
	}
	for i := cursor-1; i >= first; i -= 1 {
		rt.nodes[rt.display_target[i].owner].display_index = i
	}
	rt.stats.display_splice_count += 1
	rt.stats.display_splice_bytes_moved += u64(4*len(buffer)*size_of(Paint_Command))
	return true
}
