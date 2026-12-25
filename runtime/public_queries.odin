package alicorn

import "core:mem"

// DEFAULT_TEXT_SIZE is the logical text size used by retained text widgets.
DEFAULT_TEXT_SIZE :: f32(16)

// Node_Info is a read-only snapshot of stable node properties useful to
// application interaction and layout logic. parent identifies the immediate
// retained layout parent, or zero for a top-level node. key strings borrow runtime-owned
// storage and remain valid until the next runtime mutation, application
// description, or runtime destruction. It intentionally excludes retained
// products such as Text_Run.
Node_Info :: struct {
	id: Node_ID,
	parent: Node_ID,
	kind: Node_Kind,
	semantic_id: Semantic_ID,
	key: UI_Key,
	bounds: Rect,
	hit_bounds: Rect,
	active: bool,
	disabled: bool,
	focusable: bool,
	text_input_target: bool,
	focused: bool,
	captured: bool,
	split_owner: Node_ID,
	split_position: f32,
	split_preferred_position: f32,
	split_dragging: bool,
	text_geometry_available: bool,
	text_content_width, text_content_height: f32,
	scroll_offset_x, scroll_offset_y: f32,
	scroll_content_width, scroll_content_height: f32,
	scroll_viewport_width, scroll_viewport_height: f32,
	scroll_viewport_bounds: Rect,
	scroll_geometry_resolved: bool,
}

// Text_Line_Geometry describes one retained visual line in absolute logical
// window coordinates. Byte boundaries are local to the retained text value.
Text_Line_Geometry :: struct {
	index: int,
	byte_start, byte_end: int,
	bounds: Rect,
}

// Text_Field_Interaction is a read-only snapshot of editing state for one
// active retained text field. Selection and caret offsets are UTF-8 byte
// offsets normalized to grapheme boundaries in the field's current value.
Text_Field_Interaction :: struct {
	selection_start, selection_end: int,
	caret: int,
	has_selection: bool,
	composition_active: bool,
	can_edit: bool,
	focused: bool,
}

focused_node :: proc(rt: ^Runtime) -> Node_ID {
	if rt == nil { return 0 }
	described_focus_note(rt)
	return rt.focused
}

captured_node :: proc(rt: ^Runtime) -> Node_ID {
	if rt == nil { return 0 }
	return rt.captured_node
}

// pointer_capture_owner returns the owner of any retained pointer capture,
// including built-in controls and opted-in interaction-scope captures. Hosts
// use this query for coordinate clamping and cancellation handoff.
pointer_capture_owner :: proc(rt: ^Runtime) -> Node_ID {
	if rt == nil { return 0 }
	if rt.scoped_pointer_capture_owner != 0 { return rt.scoped_pointer_capture_owner }
	return rt.captured_node
}

viewport_bounds :: proc(rt: ^Runtime) -> Rect {
	if rt == nil { return {} }
	return rt.viewport
}

// description_is_open reports whether an application description is in
// progress. Composition helpers that must not run between frames use it as a
// guard instead of reading Runtime state.
description_is_open :: proc(rt: ^Runtime) -> bool {
	return rt != nil && rt.frame_open
}

// description_requested reports whether another application description is
// queued, because something invalidated the root (an application mutation, a
// consumed interaction, a viewport or theme change) and no description has run
// since. Hosts and idle assertions use it: a settled application reports false
// until new work arrives. It is read-only and does not invalidate.
description_requested :: proc(rt: ^Runtime) -> bool {
	return rt != nil && rt.invalidated
}

// accessibility_preferences returns the accessibility appearance preferences
// resolved for the current description scope: the host's preferences, with any
// style_environment_push override applied. Outside a description it reports the
// root preferences. The result is a value; changing it does not affect the
// Runtime. Pair it with style_environment_push to derive an override that keeps
// the user's other preferences.
accessibility_preferences :: proc(rt: ^Runtime) -> Accessibility_Appearance_Preferences {
	if rt == nil { return {} }
	return rt.style_environment.accessibility
}

// system_color_scheme returns the light or dark appearance the host last
// reported, or Unknown when it cannot report one. Alicorn never switches themes
// by itself: choose the application's theme from this value during description.
// A change requests one root description, and cached regions are described again.
system_color_scheme :: proc(rt: ^Runtime) -> Color_Scheme {
	if rt == nil { return .Unknown }
	return rt.root_color_scheme
}

// style_environment_snapshot returns a copy of the style environment in effect
// for the current description scope. Use it to carry the described scope's
// theme, density, text scale and accessibility preferences to presentation that
// is described outside that scope, such as an overlay opened after the root
// closes, by passing the copy to style_environment_push. It is a value
// snapshot: it does not alias or mutate Runtime state.
style_environment_snapshot :: proc(rt: ^Runtime) -> Style_Environment {
	if rt == nil { return DEFAULT_STYLE_ENVIRONMENT }
	return rt.style_environment
}

// style_active_theme returns the theme in effect for the current description
// scope, resolving an unset environment theme to DEFAULT_STYLE_THEME_ID.
style_active_theme :: proc(rt: ^Runtime) -> Style_Theme_ID {
	if rt == nil || rt.style_environment.theme == 0 { return DEFAULT_STYLE_THEME_ID }
	return rt.style_environment.theme
}

// modal_overlay_pending reports whether a modal overlay other than except has
// already been described in the current description. modal_overlay_root answers
// the same question for the retained tree, which only advances during
// reconciliation; this query closes the same-frame gap so a component can
// decline to open over another component's modal. It scans the pending
// description once, so call it at decision points rather than per node.
modal_overlay_pending :: proc(rt: ^Runtime, except: Node_ID = 0) -> bool {
	if rt == nil || !rt.frame_open { return false }
	for index := len(rt.pending)-1; index >= 0; index -= 1 {
		item := &rt.pending[index]
		if item.kind == .Description && item.description.kind == .Modal_Overlay && item.description.id != except {
			return true
		}
	}
	return false
}

// runtime_set_viewport publishes a host-owned logical viewport. It must be
// called between frames on the Runtime's owning thread. A changed viewport
// requests a fresh application description so layout and virtualized content
// can be recomputed against the new extent. Invalid values and calls during
// an open frame are rejected without mutation.
runtime_set_viewport :: proc(rt: ^Runtime, viewport: Rect) -> bool {
	if rt == nil || rt.frame_open ||
		!number_is_finite(viewport.x) || !number_is_finite(viewport.y) ||
		!number_is_finite(viewport.w) || !number_is_finite(viewport.h) ||
		viewport.w < 0 || viewport.h < 0 {
		return false
	}
	if rt.viewport == viewport { return false }
	rt.viewport = viewport
	invalidate_window(rt, "host logical viewport changed")
	return true
}

// display_scale returns the host's display/text scale, independent of the
// drawable pixel ratio used by presentation_scale_x/y. It is initialized to
// 1 and updated by native and hosted runtimes before application descriptions.
display_scale :: proc(rt: ^Runtime) -> f32 {
	if rt == nil { return 1 }
	return rt.display_scale
}

// runtime_set_display_scale publishes a host-owned display/text scale. It is
// separate from set_presentation_scale, which maps logical coordinates to
// drawable pixels and may have different X/Y values. A changed display scale
// requests a fresh description so custom DPI-dependent geometry can update.
runtime_set_display_scale :: proc(rt: ^Runtime, scale: f32) -> bool {
	if rt == nil || rt.frame_open || !number_is_finite(scale) || scale <= 0 { return false }
	if rt.display_scale == scale { return false }
	rt.display_scale = scale
	invalidate_window(rt, "host display scale changed")
	return true
}

// runtime_monotonic_now_ns returns the latest monotonic timestamp supplied by
// the owning host or motion test clock. Use it with APIs that accept absolute
// deadlines, such as notice_post. The value is zero before the host publishes
// its first clock sample; it never reads a second, unrelated clock source.
runtime_monotonic_now_ns :: proc(rt: ^Runtime) -> u64 {
	if rt == nil { return 0 }
	return rt.monotonic_now_ns
}

// focusable_descendants writes eligible focus targets beneath root in retained
// traversal order. root itself is excluded. The caller owns destination; the
// function allocates nothing. written is capped by len(destination), while
// total reports the full number of eligible descendants for sizing a buffer.
// Candidates follow focus recovery policy, including visibility, enabled
// state, presentation activity, and the active modal boundary.
focusable_descendants :: proc(
	rt: ^Runtime,
	root: Node_ID,
	destination: []Node_ID,
) -> (written, total: int) {
	if rt == nil || root == 0 { return }
	if _, found := rt.nodes[root]; !found { return }
	for id in rt.order {
		if id == root || !focus_candidate_is_valid(rt, id) { continue }
		current, found := rt.nodes[id]
		if !found || current == nil { continue }
		ancestor := current.parent
		inside := false
		for ancestor != 0 {
			if ancestor == root {
				inside = true
				break
			}
			parent, parent_found := rt.nodes[ancestor]
			if !parent_found || parent == nil { break }
			ancestor = parent.parent
		}
		if !inside { continue }
		if written < len(destination) {
			destination[written] = id
			written += 1
		}
		total += 1
	}
	return
}

// Paint_Display_List_View exposes the last completed composition for a host
// renderer. commands borrow Runtime display or scratch storage and are valid
// only until the next Runtime mutation or frame operation. Consume them
// synchronously on the Runtime's owning thread; copy the commands and any
// referenced text, image, geometry, or font resources before retaining data
// beyond that call. This is not a serialized or GPU-fence-owned render packet.
Paint_Display_List_View :: struct {
	commands: []Paint_Command,
	revision: u64,
	// Non-zero only when commands were routed for one registered presentation
	// output. This lets a presenter reject a view accidentally paired with a
	// different output that happens to have the same revision number.
	output: Presentation_Output_ID,
}

paint_display_list :: proc(rt: ^Runtime) -> (view: Paint_Display_List_View, ok: bool) {
	if rt == nil || rt.frame_open { return }
	view = Paint_Display_List_View{
		commands=rt.display[:],
		revision=rt.presentation_revision,
	}
	return view, true
}

layout_is_pending :: proc(rt: ^Runtime) -> bool {
	return rt != nil && rt.layout_pending
}

// runtime_scratch_allocator returns the runtime's frame scratch allocator.
// Allocations from it must not outlive the next runtime scratch reset.
runtime_scratch_allocator :: proc(rt: ^Runtime) -> mem.Allocator {
	if rt == nil { return {} }
	return rt.scratch_allocator
}

node_info :: proc(rt: ^Runtime, id: Node_ID) -> (info: Node_Info, ok: bool) {
	if rt == nil || id == 0 { return }
	node, found := rt.nodes[id]
	if !found || node == nil { return }
	described_focus_note(rt)
	key, key_ok := node_identity_key(rt, id)
	if !key_ok { key = UI_Unkeyed{} }
	info = Node_Info{
		id=node.id,
		parent=node.parent,
		kind=node.kind,
		semantic_id=node.semantic_id,
		key=key,
		bounds=layout_node_finalized_geometry(rt, id).bounds,
		hit_bounds=layout_node_finalized_geometry(rt, id).hit_bounds,
		active=node.active,
		disabled=node.disabled,
		focusable=node.focusable,
		text_input_target=node.text_input_target && !node.text_input_target_suspended,
		focused=rt.focused == id,
		captured=rt.captured_node == id,
		split_owner=node.split_owner,
		split_position=node.split_position,
		split_preferred_position=node.split_preferred_position,
		split_dragging=node.split_dragging,
		text_geometry_available=node.text_run_valid,
		text_content_width=node.text_run.width,
		text_content_height=node.text_run.height,
		scroll_offset_x=node.scroll_offset_x,
		scroll_offset_y=node.scroll_offset_y,
		scroll_content_width=node.scroll_content_width,
		scroll_content_height=node.scroll_content_height,
		scroll_viewport_width=node.scroll_viewport_width,
		scroll_viewport_height=node.scroll_viewport_height,
		scroll_viewport_bounds=layout_finalize_rect(node.scroll_viewport_bounds, rt.presentation_scale_x, rt.presentation_scale_y),
		scroll_geometry_resolved=node.scroll_geometry_resolved,
	}
	return info, true
}

// frame_stats_snapshot returns cumulative retained-runtime work counters as a
// value snapshot. Applications and test harnesses should use this query
// instead of reading Runtime implementation fields directly.
frame_stats_snapshot :: proc(rt: ^Runtime) -> Frame_Stats {
	if rt == nil { return {} }
	return rt.stats
}

// node_identity_key returns the explicit key for a retained node. The returned
// string variant borrows runtime-owned storage as documented by Node_Info.
node_identity_key :: proc(rt: ^Runtime, id: Node_ID) -> (key: UI_Key, ok: bool) {
	if rt == nil || id == 0 { return }
	node, found := rt.nodes[id]
	if !found || node == nil { return }
	switch node.identity_key_kind {
	case 1:
		// identity_key is the containing identity scope. The node's explicit
		// string key is stored separately as key; returning the scope here
		// makes keyed items impossible to resolve from pointer events.
		key = node.key
	case 2:
		key = node.identity_key_u64
	case 3:
		key = node.identity_key_pair
	case:
		key = UI_Unkeyed{}
		return key, false
	}
	return key, true
}

// node_by_key finds the first active node matching a typed UI key and kind.
// Prefer retaining the Node_ID returned during description; this query is for
// application flows that intentionally resolve a semantic key after a frame.
node_by_key :: proc(rt: ^Runtime, key: UI_Key, kind: Node_Kind) -> (id: Node_ID, ok: bool) {
	if rt == nil || !ui_key_is_explicit(key) { return }
	for candidate_id in rt.order {
		node, found := rt.nodes[candidate_id]
		if !found || node == nil || !node.active || node.kind != kind { continue }
		switch value in key {
		case string:
			if node.identity_key_kind == 1 && node.key == value { return candidate_id, true }
		case u64:
			if node.identity_key_kind == 2 && node.identity_key_u64 == value { return candidate_id, true }
		case UI_Key_Pair:
			if node.identity_key_kind == 3 && node.identity_key_pair == value { return candidate_id, true }
		case UI_Unkeyed:
			// Unkeyed items cannot be resolved semantically.
		}
	}
	return
}

// text_field_value returns the borrowed value of an active retained text
// field. The value remains valid until that field is mutated (including by
// input), the next application description, or runtime destruction. Clone it
// before retaining it in application state.
text_field_value :: proc(rt: ^Runtime, id: Node_ID) -> (value: string, ok: bool) {
	if rt == nil || id == 0 { return }
	node, found := rt.nodes[id]
	if !found || node == nil || !node.active || node.kind != .Text_Field { return }
	return node.text, true
}

// text_field_interaction returns normalized selection, caret, composition,
// and editability state without exposing the retained node. The result is a
// snapshot; query it again after input or a runtime update.
text_field_interaction :: proc(rt: ^Runtime, id: Node_ID) -> (state: Text_Field_Interaction, ok: bool) {
	if rt == nil || id == 0 { return }
	node, found := rt.nodes[id]
	if !found || node == nil || !node.active || node.kind != .Text_Field { return }
	start := min(node.selection_anchor.byte, node.selection_focus.byte)
	end := max(node.selection_anchor.byte, node.selection_focus.byte)
	state = Text_Field_Interaction{
		selection_start=start,
		selection_end=end,
		caret=node.caret.byte,
		has_selection=start != end,
		composition_active=node.composition.active,
		can_edit=node.focusable && !node.disabled,
		focused=rt.focused == id,
	}
	described_focus_note(rt)
	ok = true
	return
}

// text_change_destroy releases the owned result returned by text input APIs.
// Pass the Runtime that produced the result. A nil Runtime leaves the result
// untouched so its ownership is not silently discarded.
text_change_destroy :: proc(rt: ^Runtime, change: ^Text_Change) {
	if change == nil || rt == nil { return }
	if len(change.text) > 0 { delete(change.text, rt.persistent_allocator) }
	change^ = {}
}

// text_node_line_count returns the number of visual lines in an active shaped
// Text or Text_Field node, or zero when its run is unavailable.
text_node_line_count :: proc(rt: ^Runtime, id: Node_ID) -> int {
	if rt == nil || id == 0 { return 0 }
	node, found := rt.nodes[id]
	if !found || node == nil || !node.active || !node.text_run_valid { return 0 }
	return len(node.text_run.lines)
}

// text_node_line_geometry returns retained visual-line bounds and byte range.
// Geometry is in logical window coordinates, matching text_node_hit_test.
text_node_line_geometry :: proc(rt: ^Runtime, id: Node_ID, index: int) -> (line: Text_Line_Geometry, ok: bool) {
	if rt == nil || id == 0 { return }
	node, found := rt.nodes[id]
	if !found || node == nil || !node.active || !node.text_run_valid ||
	   (node.kind != .Text && node.kind != .Text_Field) || index < 0 || index >= len(node.text_run.lines) {
		return
	}
	shaped := node.text_run.lines[index]
	bounds := layout_node_finalized_geometry(rt, id).bounds
	line = Text_Line_Geometry{
		index=index,
		byte_start=shaped.byte_start,
		byte_end=shaped.byte_end,
		bounds=Rect{bounds.x+shaped.x, bounds.y+shaped.y, shaped.width, shaped.height},
	}
	return line, true
}

// text_node_hit_test_line finds a text position at x on the requested retained
// visual line. x is an absolute logical window coordinate.
text_node_hit_test_line :: proc(rt: ^Runtime, id: Node_ID, x: f32, line_index: int) -> (position: Text_Position, ok: bool) {
	line, found := text_node_line_geometry(rt, id, line_index)
	if !found { return }
	node := rt.nodes[id]
	bounds := layout_node_finalized_geometry(rt, id).bounds
	position = text_run_hit_test(&node.text_run, x-bounds.x, line.bounds.y-bounds.y+line.bounds.h*0.5, rt.scratch_allocator)
	return position, true
}

// runtime_text_run_build shapes temporary application text with Alicorn's
// retained text engine and the same text normalization/style path. The caller
// owns the returned run and must call text_run_destroy. Use DEFAULT_TEXT_SIZE
// when matching standard retained text widgets.
runtime_text_run_build :: proc(
	rt: ^Runtime,
	value: string,
	size: f32 = DEFAULT_TEXT_SIZE,
	max_width: f32 = 0,
	font := Font_Role.UI,
	font_weight: f32 = FONT_WEIGHT_REGULAR,
	overflow := Text_Overflow.Wrap,
	editable := false,
	text_style_spans: []Text_Style_Span = nil,
	allocator := context.allocator,
	scratch_allocator := context.temp_allocator,
) -> (run: Text_Run, ok: bool) {
	if rt == nil { return }
	return text_run_build_with_overflow(
		&rt.text_engine, value, size, max_width, allocator, scratch_allocator,
		font, font_weight, overflow, editable, text_style_spans,
	)
}
