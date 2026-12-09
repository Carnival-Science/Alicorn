package alicorn

// Pointer cursor.
//
// The runtime decides which cursor the pointer should show; hosts own the
// window system and apply it. An editable text field and selectable text show
// the text cursor, a split handle shows its resize cursor, and everything else,
// including buttons and menu rows, keeps the ordinary arrow the way native
// desktop controls do. A disabled field keeps the arrow because the pointer
// cannot edit it.

Cursor_Kind :: enum u8 {
	Default,
	Text,
	Resize_Horizontal,
	Resize_Vertical,
}

// pointer_cursor reports the cursor for the pointer's current position. While a
// press is captured, the captured node decides, so a selection or split drag
// keeps its cursor when the pointer leaves the control.
pointer_cursor :: proc(rt: ^Runtime) -> Cursor_Kind {
	if rt == nil { return .Default }
	id := rt.captured_node if rt.captured_node != 0 else rt.last_hovered
	node, found := rt.nodes[id]
	if id == 0 || !found || !node.active || !node_is_presentation_active(rt, id) { return .Default }
	#partial switch node.kind {
	case .Text_Field:
		return .Default if node.disabled else .Text
	case .Text:
		return .Text if node.text_interaction else .Default
	case .Split_Handle:
		// The handle's axis is the axis of the split it resizes: a horizontal
		// split places its panes side by side, so the pointer moves horizontally.
		return .Resize_Horizontal if node.split_axis == .Horizontal else .Resize_Vertical
	}
	return .Default
}
