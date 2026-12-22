package alicorn

// The read seam for tools that need to know what a retained node holds for
// presentation: editor traces, inspectors, paint assertions. Application layout
// and interaction logic wants node_info, which is smaller.

// Node_Text_Run_Summary identifies the shaped text a node retains, without the
// glyphs.
Node_Text_Run_Summary :: struct {
	valid: bool,
	width, height, size, max_width: f32,
	font: Font_Role,
	font_source: Text_Font_Source,
	font_weight: f32,
	font_generation, style_hash: u64,
}

// Node_Presentation is a read-only snapshot of one retained node. label, text
// and the span slices borrow runtime-owned storage: use them before the next
// runtime mutation, application description, or runtime destruction.
Node_Presentation :: struct {
	id, parent: Node_ID,
	kind: Node_Kind,
	label, text: string,
	bounds, hit_bounds, clip: Rect,
	font: Font_Role,
	text_style: Text_Style,
	style_environment: Style_Environment,
	text_style_spans: []Text_Style_Span,
	text_paint_spans: []Text_Paint_Span,
	text_run: Node_Text_Run_Summary,
	color: Color,
	paints_background: bool,
	// paint_hash changes when the node's retained paint inputs do.
	paint_hash: u64,
	active, selected, hovered, pressed, shows_caret: bool,
}

// node_presentation returns that snapshot, and false for a zero or unknown id.
node_presentation :: proc(rt: ^Runtime, id: Node_ID) -> (presentation: Node_Presentation, ok: bool) {
	if rt == nil || id == 0 { return }
	node, found := rt.nodes[id]
	if !found || node == nil { return }
	geometry := layout_node_finalized_geometry(rt, id)
	presentation = Node_Presentation{
		id=node.id,
		parent=node.parent,
		kind=node.kind,
		label=node.label,
		text=node.text,
		bounds=geometry.bounds,
		hit_bounds=geometry.hit_bounds,
		clip=geometry.clip,
		font=node.font,
		text_style=node.text_style,
		style_environment=node.style_environment,
		text_style_spans=node.text_style_spans[:],
		text_paint_spans=node.text_paint_spans[:],
		color=node.color,
		paints_background=node.paint_background,
		paint_hash=node.paint_hash,
		active=node.active,
		selected=node.selected,
		hovered=node.hovered,
		pressed=node.pressed,
		shows_caret=node.text_interaction_show_caret,
	}
	if node.text_run_valid {
		run := node.text_run
		presentation.text_run = Node_Text_Run_Summary{
			valid=true,
			width=run.width,
			height=run.height,
			size=run.size,
			max_width=run.max_width,
			font=run.font,
			font_source=run.font_source,
			font_weight=run.font_weight,
			font_generation=run.font_generation,
			style_hash=run.style_hash,
		}
	}
	return presentation, true
}

// retained_node_order returns the retained nodes in tree order, each parent
// before its children. Like paint_display_list it borrows runtime storage and
// fails while a description is open.
retained_node_order :: proc(rt: ^Runtime) -> (ids: []Node_ID, ok: bool) {
	if rt == nil || rt.frame_open { return }
	return rt.order[:], true
}

// node_is_within reports whether id is ancestor or one of its descendants.
node_is_within :: proc(rt: ^Runtime, id, ancestor: Node_ID) -> bool {
	if rt == nil || id == 0 || ancestor == 0 { return false }
	current := id
	// Bounded by the node count, so a corrupt parent cycle cannot spin.
	for _ in 0..=len(rt.nodes) {
		if current == ancestor { return true }
		node, found := rt.nodes[current]
		if !found || node == nil || node.parent == 0 { return false }
		current = node.parent
	}
	return false
}
