package alicorn

import runa "../third_party/Runa"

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

// Text_Cut is one way a node's own box cuts off its text or label.
Text_Cut :: enum u8 {
	// The shaped run shows a shortened value that ends in an ellipsis.
	Ellipsized,
	// The shaped run is wider than the box the node gives it, or glyph ink
	// reaches above or below that box. Paint clips the excess, or lets wrapping
	// text spill past the node's bounds. Empty line spacing outside the box does
	// not count.
	Width,
	Height,
}

Text_Cuts :: bit_set[Text_Cut; u8]

// TEXT_CUT_TOLERANCE absorbs layout-unit rounding and antialiased edges, in logical units.
TEXT_CUT_TOLERANCE :: f32(0.5)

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
	// text_cut is empty when the node shows its whole text or label, or has
	// none. It compares the node with its own box only: clipping by an ancestor
	// or the window is not included, so a row scrolled out of view reports
	// nothing. A text field scrolls its value and never reports.
	text_cut: Text_Cuts,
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
		text_cut=node_text_cut(rt, node),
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

// node_text_box is the box paint lays a node's text or label out in.
@(private)
node_text_box :: proc(node: ^Node) -> Rect {
	bounds := node.bounds
	#partial switch node.kind {
	case .Button:
		box := button_content_bounds(node)
		if node.icon_id != .None { box.w = maxf(box.w-ICON_TRAILING_SLOT_WIDTH, 0) }
		return box
	case .Checkbox:
		return Rect{bounds.x+30, bounds.y, maxf(bounds.w-34, 0), bounds.h}
	case .Slider:
		return Rect{bounds.x+8, bounds.y+1, maxf(bounds.w-16, 0), maxf(bounds.h-14, 0)}
	}
	return bounds
}

// node_text_clip is the part of box that paint clips a node's text to. The
// primary face sets the line height, so marks of a fallback script can pass the
// top or bottom of a box that holds every line. Such a box clips only the sides.
@(private)
node_text_clip :: proc(node: ^Node, box: Rect) -> Rect {
	run := &node.text_run
	if !node.text_run_valid || run.font_source != .Fallback || run.height > box.h+TEXT_CUT_TOLERANCE { return box }
	return Rect{box.x, box.y-run.size*0.5, box.w, box.h+run.size}
}

// button_content_bounds is a button's bounds inside its padding.
@(private)
button_content_bounds :: proc(node: ^Node) -> Rect {
	padding_x := maxf(node.button_content_style.padding_x, 0)
	padding_y := maxf(node.button_content_style.padding_y, 0)
	return Rect{
		node.bounds.x + padding_x,
		node.bounds.y + padding_y,
		maxf(node.bounds.w - 2*padding_x, 0),
		maxf(node.bounds.h - 2*padding_y, 0),
	}
}

@(private)
node_text_cut :: proc(rt: ^Runtime, node: ^Node) -> (cut: Text_Cuts) {
	if !node.text_run_valid || node.kind == .Text_Field || !node_is_presentation_active(rt, node.id) { return }
	run := &node.text_run
	// An ellipsized run keeps the whole value as its source.
	if run.source_value_override { cut += {.Ellipsized} }
	if len(run.value) == 0 { return }
	box := node_text_box(node)
	if run.width > box.w+TEXT_CUT_TOLERANCE { cut += {.Width} }
	// The run fits when its line boxes do; node_text_clip lets fallback ink leave
	// them. When they do not, only ink counts: a box a little shorter than the
	// line spacing still shows every glyph.
	if run.height > box.h+TEXT_CUT_TOLERANCE {
		// Where paint puts the box's top edge, measured down from the run's.
		top: f32 = 0
		if node.kind == .Button {
			#partial switch node.button_content_style.vertical {
			case .Center: top = (run.height-box.h)/2
			case .End: top = run.height-box.h
			}
		}
		if text_ink_leaves(rt, run, top-TEXT_CUT_TOLERANCE, top+box.h+TEXT_CUT_TOLERANCE) { cut += {.Height} }
	}
	return
}

// text_ink_leaves reports whether any glyph outline reaches above top or below
// bottom, both measured down from the run's origin.
@(private)
text_ink_leaves :: proc(rt: ^Runtime, run: ^Text_Run, top, bottom: f32) -> bool {
	outline: runa.Outline
	outline.points = make(type_of(outline.points), rt.scratch_allocator)
	outline.contour_ends = make(type_of(outline.contour_ends), rt.scratch_allocator)
	defer {
		delete(outline.points)
		delete(outline.contour_ends)
	}
	for glyph in run.glyphs {
		if glyph.control_advance { continue }
		ascent, descent, inked := text_glyph_ink(&rt.text_engine, glyph.font_face, glyph.glyph_id, run.size, &outline)
		// A space draws nothing and cannot be cut.
		if !inked { continue }
		if glyph.y-ascent < top || glyph.y+descent > bottom { return true }
	}
	return false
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
