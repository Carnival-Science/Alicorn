#+vet explicit-allocators
package alicorn

import "core:fmt"
import "core:mem"

hash_style :: proc(style: Layout_Style) -> u64 {
	h: u64 = 1469598103934665603
	h = hash_mix(h, u64(style.direction))
	h = hash_mix(h, u64(transmute(u32)style.width))
	h = hash_mix(h, u64(transmute(u32)style.height))
	h = hash_mix(h, u64(transmute(u32)style.min_width))
	h = hash_mix(h, u64(transmute(u32)style.max_width))
	h = hash_mix(h, u64(transmute(u32)style.min_height))
	h = hash_mix(h, u64(transmute(u32)style.max_height))
	h = hash_mix(h, u64(transmute(u32)style.grow))
	h = hash_mix(h, u64(transmute(u32)style.padding))
	h = hash_mix(h, u64(transmute(u32)style.gap))
	h = hash_mix(h, u64(style.align))
	h = hash_mix(h, u64(style.clip ? 1 : 0))
	h = hash_mix(h, u64(style.compress_weight))
	h = hash_mix(h, u64(style.options))
	return h
}

hash_color :: proc(color: Color) -> u64 {
	h: u64 = 1469598103934665603
	h = hash_mix(h, u64(transmute(u32)color.r))
	h = hash_mix(h, u64(transmute(u32)color.g))
	h = hash_mix(h, u64(transmute(u32)color.b))
	h = hash_mix(h, u64(transmute(u32)color.a))
	return h
}

hash_style_environment :: proc(environment: Style_Environment_Core) -> u64 {
	h := hash_mix(1469598103934665603, u64(environment.theme))
	h = hash_mix(h, u64(transmute(u32)environment.density))
	h = hash_mix(h, u64(transmute(u32)environment.text_scale))
	h = hash_mix(h, u64(u32(environment.accent)))
	return h
}

hash_accessibility_appearance :: proc(preferences: Accessibility_Appearance_Preferences) -> u64 {
	h := u64(1469598103934665603)
	h = hash_mix(h, u64(preferences.increased_contrast ? 1 : 0))
	h = hash_mix(h, u64(preferences.reduce_motion ? 1 : 0))
	h = hash_mix(h, u64(preferences.reduce_transparency ? 1 : 0))
	h = hash_mix(h, u64(preferences.differentiate_without_color ? 1 : 0))
	return h
}

hash_text_paint_spans :: proc(spans: []Text_Paint_Span) -> u64 {
	h: u64 = 1469598103934665603
	effective_count: u64 = 0
	for span in spans { if text_paint_span_has_effect(span) { effective_count += 1 } }
	h = hash_mix(h, effective_count)
	for span in spans {
		if !text_paint_span_has_effect(span) { continue }
		h = hash_mix(h, u64(span.start))
		h = hash_mix(h, u64(span.end))
		h = hash_mix(h, hash_color(span.color))
		h = hash_mix(h, u64(span.color_set ? 1 : 0))
		h = hash_mix(h, u64(span.underline ? 1 : 0))
		h = hash_mix(h, u64(span.strikethrough ? 1 : 0))
		h = hash_mix(h, hash_color(span.background))
		h = hash_mix(h, u64(span.background_set ? 1 : 0))
	}
	return h
}

hash_text_style_spans :: proc(spans: []Text_Style_Span) -> u64 {
	h: u64 = 1469598103934665603
	effective_count: u64 = 0
	for span in spans { if text_style_span_has_effect(span) { effective_count += 1 } }
	h = hash_mix(h, effective_count)
	for span in spans {
		if !text_style_span_has_effect(span) { continue }
		h = hash_mix(h, u64(span.start))
		h = hash_mix(h, u64(span.end))
		h = hash_mix(h, u64(span.font_weight_set ? 1 : 0))
		h = hash_mix(h, u64(transmute(u32)effective_font_weight(span.font_weight)))
		h = hash_mix(h, u64(span.italic ? 1 : 0))
		h = hash_mix(h, u64(span.italic_set ? 1 : 0))
		h = hash_mix(h, u64(span.slant))
		h = hash_mix(h, u64(span.slant_set ? 1 : 0))
	}
	return h
}

hash_button_content_style :: proc(style: Button_Content_Style) -> u64 {
	h: u64 = 1469598103934665603
	h = hash_mix(h, u64(style.horizontal))
	h = hash_mix(h, u64(style.vertical))
	h = hash_mix(h, u64(transmute(u32)style.padding_x))
	h = hash_mix(h, u64(transmute(u32)style.padding_y))
	return h
}

description_hash :: proc(
	d: Description,
	semantic_surface_style: Semantic_Surface_Style,
	visual_part: Visual_Part_Style,
	accessibility: Accessibility_Appearance_Preferences,
) -> u64 {
	h := hash_mix(hash_string(d.label), hash_string(d.text))
	h = hash_mix(h, hash_string(d.tooltip_text))
	h = hash_mix(h, u64(d.tooltip_delay_ms))
	h = hash_mix(h, hash_text_paint_spans(d.text_paint_spans))
	h = hash_mix(h, hash_text_style_spans(d.text_style_spans))
	h = hash_mix(h, u64(d.kind))
	h = hash_mix(h, u64(d.icon_id))
	h = hash_mix(h, u64(d.font))
	// Issue #229 phase 2 hash-coverage audit. These copied fields previously
	// escaped the description hash and have no other typed product hash:
	// region membership and the semantic id never reach paint/layout/measure,
	// and scroll line metrics drive scrollbar geometry and line stepping while
	// being absent from layout_hash. Every other copied field is either already
	// hashed here or gated by layout_hash, paint_hash, or measure_input_hash;
	// the reuse gate itself compares all of them exactly.
	h = hash_mix(h, u64(d.region ? 1 : 0))
	h = hash_mix(h, d.semantic_id.namespace)
	h = hash_mix(h, d.semantic_id.value)
	h = hash_mix(h, u64(transmute(u32)d.scroll_line_height))
	h = hash_mix(h, u64(transmute(u32)d.scroll_line_width))
	if d.kind == .Button {
		h = hash_mix(h, hash_button_content_style(d.button_content_style))
		h = hash_mix(h, u64(d.button_variant))
		h = hash_mix(h, u64(d.button_look))
		h = hash_mix(h, u64(d.button_presentation))
	}
	if node_has_text_product(d.kind, d.button_presentation) {
		h = hash_mix(h, u64(transmute(u32)effective_font_weight(d.text_style.font_weight)))
		h = hash_mix(h, u64(transmute(u32)text_style_requested_size(d.text_style, DEFAULT_STYLE_ENVIRONMENT)))
		h = hash_mix(h, u64(d.text_style.overflow))
		h = hash_mix(h, u64(d.text_style.slant))
	}
	h = hash_mix(h, hash_style_environment(d.style_environment))
	h = hash_mix(h, hash_accessibility_appearance(accessibility))
	h = hash_mix(h, u64(d.style_scope_boundary ? 1 : 0))
	h = hash_mix(h, hash_positioned_placement(d.placement))
	h = hash_mix(h, u64(d.adaptive_owner ? 1 : 0))
	h = hash_mix(h, u64(d.adaptive_alternative ? 1 : 0))
	h = hash_mix(h, u64(transmute(u32)d.adaptive_min_width))
	h = hash_mix(h, d.paint_value)
	h = hash_mix(h, u64(d.text_input_target ? 1 : 0))
	h = hash_mix(h, u64(d.text_menu_suppressed ? 1 : 0))
	h = hash_mix(h, u64(d.text_field_focus_content ? 1 : 0))
	h = hash_mix(h, u64(transmute(u32)d.control_value))
	h = hash_mix(h, u64(transmute(u32)d.control_minimum))
	h = hash_mix(h, u64(transmute(u32)d.control_maximum))
	h = hash_mix(h, u64(transmute(u32)d.control_step))
	h = hash_mix(h, hash_color(d.color))
	h = hash_mix(h, u64(d.paint_background ? 1 : 0))
	h = hash_mix(h, semantic_surface_style_hash(semantic_surface_style))
	h = hash_mix(h, visual_part_style_hash(visual_part))
	h = hash_mix(h, u64(d.text_interaction ? 1 : 0))
	if d.text_interaction {
		h = hash_mix(h, u64(d.text_interaction_anchor.byte))
		h = hash_mix(h, u64(d.text_interaction_anchor.affinity))
		h = hash_mix(h, u64(d.text_interaction_focus.byte))
		h = hash_mix(h, u64(d.text_interaction_focus.affinity))
		h = hash_mix(h, u64(d.text_interaction_show_caret ? 1 : 0))
		h = hash_mix(h, u64(d.text_selection_background))
	}
	h = hash_mix(h, u64(d.visual_row_enabled ? 1 : 0))
	if d.visual_row_enabled {
		h = hash_mix(h, u64(d.visual_row_text_node))
		h = hash_mix(h, u64(d.visual_row_position.byte))
		h = hash_mix(h, u64(d.visual_row_position.affinity))
		h = hash_mix(h, hash_color(d.visual_row_color))
	}
	h = hash_mix(h, d.region_revision)
	h = hash_mix(h, u64(d.surface_kind))
	h = hash_mix(h, u64(d.surface_interaction))
	h = hash_mix(h, u64(d.surface_pixel_width))
	h = hash_mix(h, u64(d.surface_pixel_height))
	h = hash_mix(h, u64(transmute(u32)d.surface_dpi_scale))
	h = hash_mix(h, u64(transmute(u32)d.scroll_offset_y))
	h = hash_mix(h, u64(transmute(u32)d.scroll_offset_x))
	h = hash_mix(h, u64(transmute(u32)d.scroll_content_height))
	h = hash_mix(h, u64(d.scroll_content_height_auto ? 1 : 0) | u64(d.scroll_content_width_auto ? 2 : 0))
	h = hash_mix(h, u64(transmute(u32)d.scroll_viewport_height))
	h = hash_mix(h, u64(transmute(u32)d.scroll_line_height))
	h = hash_mix(h, u64(transmute(u32)d.scroll_content_width))
	h = hash_mix(h, u64(transmute(u32)d.scroll_viewport_width))
	h = hash_mix(h, u64(transmute(u32)d.scroll_line_width))
	h = hash_mix(h, u64(d.scroll_axes))
	h = hash_mix(h, u64(d.scroll_axis_behavior))
	h = hash_mix(h, u64(d.scrollbar_policy))
	h = hash_mix(h, u64(d.scrollbar_thumb_role))
	return h
}

measure_input_hash_base :: proc(d: Description) -> (u64, bool) {
	h: u64 = 1469598103934665603
	h = hash_mix(h, u64(d.kind))
	#partial switch d.kind {
	case .Button:
		if d.button_presentation != .Default { return h, false }
		h = hash_mix(h, hash_string(d.label))
	case .Checkbox, .Slider:
		h = hash_mix(h, hash_string(d.label))
	case .Text, .Text_Field:
		h = hash_mix(h, hash_string(d.text))
	case .Scroll_Region:
		if !layout_size_is_fit_content(d.style.height) { return h, false }
		if !d.scroll_content_height_auto {
			h = hash_mix(h, u64(transmute(u32)d.scroll_content_height))
		}
	case:
		return h, false
	}
	h = hash_mix(h, hash_text_style_spans(d.text_style_spans))
	h = hash_mix(h, u64(d.font))
	h = hash_mix(h, u64(transmute(u32)effective_font_weight(d.text_style.font_weight)))
	h = hash_mix(h, u64(transmute(u32)text_style_requested_size(d.text_style, DEFAULT_STYLE_ENVIRONMENT)))
	h = hash_mix(h, u64(d.text_style.overflow))
	h = hash_mix(h, u64(d.text_style.slant))
	// Local layout inputs are fingerprinted together with text because they
	// affect the measured product. Inherited metric/typography changes are
	// represented by typed dependency generations, not duplicated here.
	// Paint-only state is intentionally omitted.
	h = hash_mix(h, u64(transmute(u32)d.style.height))
	h = hash_mix(h, u64(transmute(u32)d.style.min_width))
	h = hash_mix(h, u64(transmute(u32)d.style.max_width))
	h = hash_mix(h, u64(transmute(u32)d.style.min_height))
	h = hash_mix(h, u64(transmute(u32)d.style.max_height))
	if d.kind == .Button {
		h = hash_mix(h, hash_button_content_style(d.button_content_style))
		h = hash_mix(h, u64(d.button_presentation))
	}
	return h, true
}

measure_input_hash :: proc(d: Description) -> u64 {
	h, width_is_input := measure_input_hash_base(d)
	if width_is_input { h = hash_mix(h, u64(transmute(u32)d.style.width)) }
	return h
}

measure_input_observe :: proc(rt: ^Runtime, id: Node_ID, next_hash: u64) -> bool {
	if rt == nil || id == 0 { return false }
	state := rt.measure_states[id]
	if state.input_revision == 0 {
		state.input_hash = next_hash
		state.input_revision = 1
		rt.measure_states[id] = state
		return true
	}
	if state.input_hash == next_hash { return false }
	state.input_hash = next_hash
	state.input_revision += 1
	if state.input_revision == 0 {
		// Zero denotes an uninitialized revision and is never reused as valid.
		state.input_revision = 1
		state.cache_key.valid = false
	}
	rt.measure_states[id] = state
	return true
}

layout_hash :: proc(d: Description) -> u64 {
	style_input := d.style
	if node_has_text_product(d.kind, d.button_presentation) {
		// Leaf size constraints belong to retained measurement. A changed
		// constraint is not itself parent layout invalidation; the measured
		// output comparison decides whether placement needs another pass. The
		// remaining style fields (especially grow) still affect parent policy.
		style_input.width = -1
		style_input.height = -1
		style_input.min_width = 0
		style_input.max_width = -1
		style_input.min_height = 0
		style_input.max_height = -1
	}
	h := hash_mix(hash_style(style_input), u64(d.parent))
	h = hash_mix(h, hash_positioned_layout(d.placement))
	for axis in Layout_Axis {
		h = hash_mix(h, u64(axis in d.layout_boundary_axes ? 1 : 0))
	}
	h = hash_mix(h, u64(d.adaptive_owner ? 1 : 0))
	h = hash_mix(h, u64(d.adaptive_alternative ? 1 : 0))
	h = hash_mix(h, u64(transmute(u32)d.adaptive_min_width))
	if d.kind == .Context_Menu_Panel {
		h = hash_mix(h, u64(transmute(u32)d.context_menu_bounds.x))
		h = hash_mix(h, u64(transmute(u32)d.context_menu_bounds.y))
		h = hash_mix(h, u64(transmute(u32)d.context_menu_bounds.w))
		h = hash_mix(h, u64(transmute(u32)d.context_menu_bounds.h))
	}
	// Scrolling changes realized child geometry even when the description and
	// child set remain otherwise identical. Keep both the logical offset and
	// the residual layout offset in this dependency: the former is the public
	// scroll position and the latter is the value used by virtualized layout.
	h = hash_mix(h, u64(transmute(u32)d.scroll_offset_y))
	h = hash_mix(h, u64(transmute(u32)d.scroll_offset_x))
	h = hash_mix(h, u64(transmute(u32)d.layout_scroll_offset_y))
	h = hash_mix(h, u64(transmute(u32)d.layout_scroll_offset_x))
	// Scroll-region content extents and scrollbar policy affect both the
	// reserved viewport and its descendant clipping, so they are layout inputs.
	h = hash_mix(h, u64(transmute(u32)d.scroll_content_width))
	h = hash_mix(h, u64(transmute(u32)d.scroll_content_height))
	h = hash_mix(h, u64(d.scroll_content_height_auto ? 1 : 0) | u64(d.scroll_content_width_auto ? 2 : 0))
	h = hash_mix(h, u64(transmute(u32)d.scroll_viewport_width))
	h = hash_mix(h, u64(transmute(u32)d.scroll_viewport_height))
	h = hash_mix(h, u64(d.scroll_axes))
	h = hash_mix(h, u64(d.scrollbar_policy))
	h = hash_mix(h, u64(d.split_axis))
	h = hash_mix(h, u64(d.grid_item ? 1 : 0))
	h = hash_mix(h, u64(d.grid_row))
	h = hash_mix(h, u64(d.grid_column))
	h = hash_mix(h, u64(d.grid_row_span))
	h = hash_mix(h, u64(d.grid_column_span))
	h = hash_mix(h, u64(d.grid_align_x))
	h = hash_mix(h, u64(d.grid_align_y))
	h = hash_mix(h, u64(transmute(u32)d.split_min_first))
	h = hash_mix(h, u64(transmute(u32)d.split_min_second))
	h = hash_mix(h, u64(transmute(u32)d.split_handle_size))
	h = hash_mix(h, u64(transmute(u32)d.split_hit_size))
	return h
}

layout_hash_pending :: proc(d: Description, item: Pending_Item) -> u64 {
	h := layout_hash(d)
	if d.kind == .Grid {
		h = hash_mix(h, grid_track_config_hash(item.grid_columns, item.grid_rows, item.grid_gap_x, item.grid_gap_y))
	}
	return h
}

paint_hash :: proc(d: Description, retained_description_hash: u64, scroll_focus_visual := Scroll_Focus_Visual.Outline) -> u64 {
	// The description hash covers the common values used by paint. Reuse it
	// here instead of hashing strings, spans, style inputs, and sidecars twice
	// for each node during reconciliation.
	h := retained_description_hash
	h = hash_mix(h, u64(d.focusable ? 1 : 0))
	h = hash_mix(h, u64(d.selected ? 1 : 0))
	h = hash_mix(h, u64(d.disabled ? 1 : 0))
	// This sparse presentation policy must not invalidate description, measure,
	// or layout products when a retained region switches its focus indication.
	if d.kind == .Scroll_Region { h = hash_mix(h, u64(scroll_focus_visual)) }
	return h
}

rect_equal :: proc(a, b: Rect) -> bool {
	return a.x == b.x && a.y == b.y && a.w == b.w && a.h == b.h
}

mark_dirty :: proc(node: ^Node, reason: string, description, layout, paint, composite: bool, allocator := context.allocator) {
	previous_measure := dirty_has(node.dirty, .Measure)
	previous_layout := dirty_has(node.dirty, .Layout)
	previous_paint := dirty_has(node.dirty, .Paint)
	previous_composite := dirty_has(node.dirty, .Composite)
	node.dirty = {}
	dirty_set(&node.dirty, .Description, description)
	dirty_set(&node.dirty, .Measure, previous_measure)
	dirty_set(&node.dirty, .Layout, layout || previous_layout)
	dirty_set(&node.dirty, .Paint, paint || previous_paint)
	dirty_set(&node.dirty, .Composite, composite || previous_composite)
	new_work := description || layout || paint || composite
	if new_work && !previous_paint && node.last_reason != reason {
		if len(node.last_reason) > 0 { delete(node.last_reason, allocator) }
		node.last_reason = owned(reason, allocator)
	}
}

replace_owned :: proc(destination: ^string, value: string, allocator := context.allocator) {
	if destination^ == value { return }
	if len(destination^) > 0 { delete(destination^, allocator) }
	destination^ = owned(value, allocator)
}

replace_site :: proc(destination: ^Source_Site, value: Source_Site, allocator := context.allocator) {
	replace_owned(&destination.file, value.file, allocator)
	replace_owned(&destination.component, value.component, allocator)
	destination.line = value.line
	destination.column = value.column
}

release_node_strings :: proc(node: ^Node, allocator := context.allocator) {
	if len(node.site.file) > 0 { delete(node.site.file, allocator) }
	if len(node.site.component) > 0 { delete(node.site.component, allocator) }
	if len(node.key) > 0 { delete(node.key, allocator) }
	if len(node.label) > 0 { delete(node.label, allocator) }
	if len(node.text) > 0 { delete(node.text, allocator) }
	if len(node.tooltip_text) > 0 { delete(node.tooltip_text, allocator) }
	if len(node.text_paint_spans) > 0 { delete(node.text_paint_spans) }
	if len(node.text_style_spans) > 0 { delete(node.text_style_spans) }
	if len(node.identity_key) > 0 { delete(node.identity_key, allocator) }
	if len(node.last_reason) > 0 { delete(node.last_reason, allocator) }
	node.site = Source_Site{}
	node.key, node.label, node.text, node.tooltip_text, node.identity_key, node.last_reason = "", "", "", "", "", ""
}

node_has_text_product :: proc(kind: Node_Kind, button_presentation := Button_Presentation.Default) -> bool {
	return kind == .Text || kind == .Text_Field ||
	       (kind == .Button && button_presentation == .Default) ||
	       kind == .Checkbox || kind == .Slider
}

semantic_surface_material_inputs_changed :: proc(previous, next: Semantic_Surface_Style) -> bool {
	if previous.defined != next.defined { return true }
	if !previous.defined { return false }
	return previous.shape.kind != next.shape.kind ||
	       previous.shape.corner_radius != next.shape.corner_radius ||
	       previous.shape.corner_radii != next.shape.corner_radii ||
	       previous.material != next.material ||
	       previous.physical_height != next.physical_height ||
	       previous.material_group != next.material_group ||
	       previous.open_top_edge != next.open_top_edge
}

semantic_surface_role_changed :: proc(previous, next: Semantic_Surface_Style) -> bool {
	if previous.defined != next.defined { return true }
	if !previous.defined { return false }
	if previous.fill_override_set != next.fill_override_set ||
	   !color_equal(previous.fill_override, next.fill_override) ||
	   previous.gradient.axis != next.gradient.axis ||
	   previous.gradient.end_role != next.gradient.end_role ||
	   !color_equal(previous.stroke.color, next.stroke.color) ||
	   previous.stroke.width != next.stroke.width ||
	   previous.stroke_placement != next.stroke_placement ||
	   previous.shadow != next.shadow {
		return true
	}
	switch previous_role in previous.role {
	case Style_Color_Role:
		switch next_role in next.role {
		case Style_Color_Role: return previous_role != next_role
		case Style_Extension_Color_Role_ID: return true
		}
	case Style_Extension_Color_Role_ID:
		switch next_role in next.role {
		case Style_Color_Role: return true
		case Style_Extension_Color_Role_ID: return previous_role != next_role
		}
	}
	return false
}

// reconcile_set_pointer_hit_shape maintains the sparse per-node custom hit
// shape map and counts only actual maintenance writes. Motion composition
// never calls this path: hit geometry is target-static.
reconcile_set_pointer_hit_shape :: proc(rt: ^Runtime, id: Node_ID, shape: Pointer_Hit_Shape) {
	if rt == nil || id == 0 { return }
	if shape == .Bounds {
		if _, had := rt.pointer_hit_shapes[id]; had {
			delete_key(&rt.pointer_hit_shapes, id)
			rt.stats.hit_index_updates += 1
		}
		return
	}
	if current, had := rt.pointer_hit_shapes[id]; !had || current != shape {
		rt.pointer_hit_shapes[id] = shape
		rt.stats.hit_index_updates += 1
	}
}

copy_node_description :: proc(
	rt: ^Runtime,
	node: ^Node,
	d: Description,
	semantic: Semantic_Descriptor,
	semantic_surface_style: Semantic_Surface_Style,
	visual_part: Visual_Part_Style,
	next_style_environment: Style_Environment,
	style_changes: Style_Domains,
) {
	// Runtime-owned copies are important: a generic description may borrow a
	// caller's string for only the duration of this procedure.
	label_changed := (d.kind == .Button || d.kind == .Checkbox || d.kind == .Slider) && node.label != d.label
	tooltip_changed := node.tooltip_text != d.tooltip_text || node.tooltip_delay_ms != d.tooltip_delay_ms
	text_changed := node.text != d.text || label_changed
	resolved_style_changes := style_changes
	if node.kind == .Text_Field && node.style_environment.theme != next_style_environment.theme {
		previous_inset := style_text_field_horizontal_inset(rt, node.style_environment)
		next_inset := style_text_field_horizontal_inset(rt, next_style_environment)
		if previous_inset != next_inset { resolved_style_changes += {.Metrics} }
	}
	previous_surface_style := rt.semantic_surfaces[node.id]
	if semantic_surface_role_changed(previous_surface_style, semantic_surface_style) {
		resolved_style_changes += {.Paint}
	}
	if semantic_surface_material_inputs_changed(previous_surface_style, semantic_surface_style) {
		resolved_style_changes += {.Material}
	}
	if style_generations_advance(&node.style_generations, resolved_style_changes) {
		style_computed_cache_invalidate(rt, node.id)
	}
	typography_changed := Style_Domain.Typography in resolved_style_changes
	font_changed := node.font != d.font
	weight_changed := effective_font_weight(node.text_style.font_weight) != effective_font_weight(d.text_style.font_weight)
	font_size_changed := text_style_requested_size(node.text_style, DEFAULT_STYLE_ENVIRONMENT) != text_style_requested_size(d.text_style, DEFAULT_STYLE_ENVIRONMENT)
	style_spans_changed := hash_text_style_spans(node.text_style_spans[:]) != hash_text_style_spans(d.text_style_spans)
	overflow_changed := node.text_style.overflow != d.text_style.overflow
	slant_changed := node.text_style.slant != d.text_style.slant
	kind_changed := node.kind != d.kind
	if kind_changed && node.kind == .Scroll_Region && d.kind != .Scroll_Region {
		// A scrollbar drag belongs to the scrolling capability. If a retained
		// owner changes back to an ordinary container, release pointer capture
		// before the next input event can address the old scrollbar geometry.
		if rt.scrollbar_drag_node == node.id {
			rt.scrollbar_drag_node = 0
			if rt.captured_node == node.id { rt.captured_node = 0 }
			rt.scrollbar_drag_axis = .Vertical
			record_trace_literal(rt, .Pointer, node.id, "scrollbar drag canceled when scrolling was disabled")
		} else if rt.captured_node == node.id {
			rt.captured_node = 0
		}
	}
	if kind_changed { style_transition_owner_cancel(rt, node.id) }
	if kind_changed && node.kind == .Text_Field {
		text_history_release(rt, node.id)
		controlled_text_field_state_clear(rt, node.id)
	}
	if node.kind == .Text_Field && node.text != d.text { text_history_reconcile(rt, node.id, d.text) }
	if node.text_run_valid && (text_changed || typography_changed || font_changed || weight_changed || font_size_changed || overflow_changed || slant_changed || style_spans_changed || kind_changed || !node_has_text_product(d.kind, d.button_presentation)) {
		text_run_destroy(&node.text_run)
		node.text_run_valid = false
	}
	if text_changed || font_changed || kind_changed || !node_has_text_product(d.kind, d.button_presentation) {
		clear_text_composition(node, rt.persistent_allocator)
	}
	replace_site(&node.site, d.site, rt.persistent_allocator)
	replace_owned(&node.key, d.key, rt.persistent_allocator)
	replace_owned(&node.label, d.label, rt.persistent_allocator)
	replace_owned(&node.text, d.text, rt.persistent_allocator)
	replace_owned(&node.tooltip_text, d.tooltip_text, rt.persistent_allocator)
	file_drag_source_set(rt, node.id, {d.file_drag_paths, d.file_drag_target})
	node.tooltip_delay_ms = d.tooltip_delay_ms
	if tooltip_changed && rt.tooltip.target == node.id { tooltip_dismiss(rt) }
	effective_count := 0
	for span in d.text_paint_spans { if text_paint_span_has_effect(span) { effective_count += 1 } }
	spans_same := len(node.text_paint_spans) == effective_count
	if spans_same {
		j := 0
		for span in d.text_paint_spans {
			if !text_paint_span_has_effect(span) { continue }
			if node.text_paint_spans[j] != span { spans_same = false; break }
			j += 1
		}
	}
	if !spans_same {
		if len(node.text_paint_spans) > 0 { delete(node.text_paint_spans) }
		node.text_paint_spans = make([dynamic]Text_Paint_Span, 0, effective_count, allocator=rt.persistent_allocator)
		for span in d.text_paint_spans {
			if text_paint_span_has_effect(span) { append(&node.text_paint_spans, span) }
		}
	}
	if style_spans_changed {
		if len(node.text_style_spans) > 0 { delete(node.text_style_spans) }
		style_count := 0
		for span in d.text_style_spans { if text_style_span_has_effect(span) { style_count += 1 } }
		node.text_style_spans = make([dynamic]Text_Style_Span, 0, style_count, allocator=rt.persistent_allocator)
		for span in d.text_style_spans {
			if text_style_span_has_effect(span) { append(&node.text_style_spans, span) }
		}
	}
	if node.parent != d.parent {
		motion_owner_snap_reparented(rt, node.id)
	}
	node.parent = d.parent
	if kind_changed && node.kind == .Custom_Surface {
		gpu_surface_image_layers_destroy(rt, node.id)
	}
	node.kind = d.kind
	node.icon_id = d.icon_id
	if d.kind == .Custom_Surface {
		if node.surface_resource_generation == 0 {
			node.surface_resource_generation = paint_next_resource_generation(rt)
		}
	} else {
		node.surface_resource_generation = 0
	}
	node.style = d.style
	// One-way: once any description declares a content-width container, the
	// content-width rules are live for this Runtime (layout_node_uses_content_width).
	if d.scroll_content_width_auto || layout_size_is_fit_content(d.style.width) { rt.content_width_declared = true }
	node.grid_row = d.grid_row
	node.grid_column = d.grid_column
	node.grid_row_span = d.grid_row_span
	node.grid_column_span = d.grid_column_span
	node.grid_item = d.grid_item
	node.grid_align_x = d.grid_align_x
	node.grid_align_y = d.grid_align_y
	node.context_menu_bounds = d.context_menu_bounds
	node.placement = d.placement
	node.font = d.font
	node.text_style = d.text_style
	node.style_environment = next_style_environment
	node.style_scope_boundary = d.style_scope_boundary
	node.layout_boundary_axes = d.layout_boundary_axes
	node.adaptive_owner = d.adaptive_owner
	if node.adaptive_alternative != d.adaptive_alternative {
		if d.adaptive_alternative { rt.retained_adaptive_alternative_nodes += 1 }
		else if rt.retained_adaptive_alternative_nodes > 0 { rt.retained_adaptive_alternative_nodes -= 1 }
	}
	node.adaptive_alternative = d.adaptive_alternative
	node.adaptive_min_width = d.adaptive_min_width
	node.button_content_style = d.button_content_style
	node.button_variant = d.button_variant
	node.button_look = d.button_look
	node.button_presentation = d.button_presentation
	node.color = d.color
	node.color_theme_resolved = d.color_theme_resolved
	node.paint_background = d.paint_background
	surface_presence_changed := node.has_semantic_surface != semantic_surface_style.defined
	if semantic_surface_style.defined {
		rt.semantic_surfaces[node.id] = semantic_surface_style
	} else {
		delete_key(&rt.semantic_surfaces, node.id)
	}
	node.has_semantic_surface = semantic_surface_style.defined
	if previous_surface_style.shadow != semantic_surface_style.shadow {
		_ = issue248_surface_effect_stack_store(rt, node.id, surface_shadow_stack(semantic_surface_style.shadow))
	}
	motion_surface_color_reconcile(rt, node.id)
	if semantic_surface_style.defined && semantic_surface_style.open_top_edge != 0 {
		rt.surface_top_edge_links[node.id] = semantic_surface_style.open_top_edge
	} else { delete_key(&rt.surface_top_edge_links, node.id) }
	if visual_part.defined {
		rt.visual_parts[node.id] = visual_part
	} else {
		delete_key(&rt.visual_parts, node.id)
	}
	node.has_visual_part = visual_part.defined
	// A computed style belongs to the family implied by the node's kind and
	// semantic surface (#260 follow-up). Drop it only when that ownership
	// changes; a cache hit also requires a matching family, provenance and
	// dependency generations, so an entry kept across descriptions of the same
	// kind cannot be reused for different inputs. Retirement drops the rest.
	if kind_changed || surface_presence_changed {
		delete_key(&rt.computed_styles, node.id)
	}
	node.paint_value = d.paint_value
	node.control_value = d.control_value
	node.control_minimum = d.control_minimum
	node.control_maximum = d.control_maximum
	node.control_step = d.control_step
	node.region_revision = d.region_revision
	node.region = d.region
	node.text_input_target = d.text_input_target
	node.text_menu_suppressed = d.text_menu_suppressed
	node.text_field_focus_content = d.text_field_focus_content
	node.text_interaction = d.text_interaction && d.kind == .Text
	node.text_interaction_anchor = d.text_interaction_anchor
	node.text_interaction_focus = d.text_interaction_focus
	node.text_interaction_show_caret = node.text_interaction && d.text_interaction_show_caret
	node.text_selection_background = d.text_selection_background
	node.visual_row_text_node = d.visual_row_text_node
	node.visual_row_position = d.visual_row_position
	node.visual_row_color = d.visual_row_color
	node.visual_row_enabled = d.visual_row_enabled
	node.focusable = (d.focusable || d.text_input_target) && !d.disabled
	if !node.text_input_target {
		node.text_input_area = Text_Input_Area{}
		node.text_input_area_set = false
	}
	node.disabled = d.disabled
	// `selected` is both an application-declared visual state and the runtime's
	// explicit selection projection. Preserve the runtime selection owner when
	// the procedural description does not mention selection, while allowing a
	// description to opt a node into the selected visual state.
	node.selected = d.selected || rt.selected == node.id
	previous_semantic_id := node.semantic_id
	if adaptive_node_has_alternative_ancestor(rt, node.id) && previous_semantic_id != d.semantic_id {
		rt.adaptive_semantic_previous_ids[node.id] = previous_semantic_id
	}
	node.semantic_id = d.semantic_id
	if !adaptive_node_has_alternative_ancestor(rt, node.id) {
		semantic_sync_node(rt, node, semantic, previous_semantic_id)
	}
	node.semantic_published = semantic.role != .None
	node.drag_source_type = d.drag_source_type
	node.drag_source_id = d.drag_source_id
	node.drop_target_type = d.drop_target_type
	node.drop_target_id = d.drop_target_id
	node.drop_target_mode = d.drop_target_mode
	node.drop_position = .None
	if rt.drag.phase == .Dragging && d.drop_target_type == rt.drag.drag_type &&
		d.drop_target_id == rt.drag.target && rt.drag.target != (Semantic_ID{}) {
		node.drop_position = rt.drag.position
		rt.drag.target_node = node.id
	}
	node.explicit_key = d.explicit_key
	node.identity_key_kind = d.identity_key_kind
	node.identity_key_pair = d.identity_key_pair
	surface_kind_changed := node.surface_kind != d.surface_kind
	node.surface_kind = d.surface_kind
	node.surface_interaction = d.surface_interaction
	node.surface_pixel_width = d.surface_pixel_width
	node.surface_pixel_height = d.surface_pixel_height
	node.surface_dpi_scale = d.surface_dpi_scale
	node.scroll_offset_y = d.scroll_offset_y
	node.scroll_offset_x = d.scroll_offset_x
	node.layout_scroll_offset_y = d.layout_scroll_offset_y
	node.layout_scroll_offset_x = d.layout_scroll_offset_x
	node.scroll_content_height = d.scroll_content_height
	node.scroll_content_height_auto = d.scroll_content_height_auto
	node.scroll_content_width_auto = d.scroll_content_width_auto
	node.scroll_viewport_height = d.scroll_viewport_height
	node.scroll_line_height = d.scroll_line_height
	node.scroll_content_width = d.scroll_content_width
	node.scroll_viewport_width = d.scroll_viewport_width
	node.scroll_line_width = d.scroll_line_width
	node.scroll_axes = d.scroll_axes
	semantic_sync_scroll(rt, node)
	node.scroll_axis_behavior = d.scroll_axis_behavior
	node.scrollbar_policy = d.scrollbar_policy
	node.scrollbar_thumb_role = d.scrollbar_thumb_role
	if kind_changed && d.kind == .Split {
		node.split_position = d.split_position
		node.split_preferred_position = d.split_position
	}
	node.split_axis = d.split_axis
	node.split_min_first = d.split_min_first
	node.split_min_second = d.split_min_second
	node.split_owner = d.split_owner
	node.split_handle_size = d.split_handle_size
	node.split_hit_size = d.split_hit_size
	if node.kind == .Custom_Surface {
		// Retained GPU payloads are independent from declarative UI rebuilds.
		// Keep the last valid payload until an explicit update/clear or the
		// surface changes between fundamentally different payload kinds.
		if kind_changed || surface_kind_changed {
			clear(&node.surface_samples)
			clear(&node.surface_segments)
			clear(&node.surface_circles)
			clear(&node.surface_rectangles)
			gpu_surface_point_markers_destroy(rt, node.id)
			gpu_surface_stroke_path_destroy(rt, node.id)
			gpu_surface_drawing_destroy(rt, node.id)
			node.surface_geometry_active = d.surface_kind != .Waveform
		}
	} else {
		clear(&node.surface_samples)
		clear(&node.surface_segments)
		clear(&node.surface_circles)
		clear(&node.surface_rectangles)
		gpu_surface_point_markers_destroy(rt, node.id)
		gpu_surface_stroke_path_destroy(rt, node.id)
		gpu_surface_drawing_destroy(rt, node.id)
		node.surface_geometry_active = false
	}
	replace_owned(&node.identity_key, d.identity_key, rt.persistent_allocator)
	node.identity_key_u64 = d.identity_key_u64
	node.identity_key_numeric = d.identity_key_numeric
	if text_changed {
		if rt.text_field_selection_owner == node.id {
			text_field_pointer_selection_cancel(rt)
			rt.captured_node = 0
			node.pressed = false
		}
		node.caret = Text_Position{len(d.text), .Leading}
		node.selection_anchor = node.caret
		node.selection_focus = node.caret
		_ = semantic_text_field_accessibility_sync(rt, node)
	}
	if d.disabled {
		node.hovered = false
		node.pressed = false
		node.control_pending = false
		if rt.drag.phase == .Candidate && rt.drag.source_node == node.id { rt.drag = {} }
		file_drag_forget(rt, node.id)
		if rt.focused == node.id { rt.focused = 0 }
		if rt.captured_node == node.id { rt.captured_node = 0 }
		if rt.text_field_selection_owner == node.id { text_field_pointer_selection_cancel(rt) }
		if rt.activation_node == node.id { rt.activation_node = 0 }
	}
	restore_apply_description_request(rt, node, d)
}

// ---------------------------------------------------------------------------
// Issue #229 phase 2: exact description reuse
//
// The retained description is the runtime's owned copy of every value the last
// applied per-node copy wrote. Instead of hashing the pending description and
// then copying it field by field, reconciliation first asks whether the
// retained node already holds exactly what the pending description asks for.
// The comparison is exact, not a fingerprint: it reads the same fields
// copy_node_description reads and rejects any doubt, so a match cannot be a
// collision. A match therefore proves that running copy_node_description and
// every hash observation would have written identical values and raised no
// side effect, and the whole copy/hash/dirty/queue tail can be skipped.
//
// Every check below cites the copy_node_description branch it replaces. Keep
// them in sync: runtime/description_reuse_test.odin mutates each field family
// and fails if a mutation stops reaching the retained node.
// ---------------------------------------------------------------------------

// description_paint_spans_match compares the retained effective spans against
// the effective spans the pending description would copy.
description_paint_spans_match :: proc(node: ^Node, d: Description) -> bool {
	index := 0
	for span in d.text_paint_spans {
		if !text_paint_span_has_effect(span) { continue }
		if index >= len(node.text_paint_spans) { return false }
		if node.text_paint_spans[index] != span { return false }
		index += 1
	}
	return index == len(node.text_paint_spans)
}

// description_style_spans_match compares the retained effective style spans
// against the pending description. copy_node_description only reallocates them
// when their hash changes; exact comparison here also refuses a hash collision.
description_style_spans_match :: proc(node: ^Node, d: Description) -> bool {
	index := 0
	for span in d.text_style_spans {
		if !text_style_span_has_effect(span) { continue }
		if index >= len(node.text_style_spans) { return false }
		if node.text_style_spans[index] != span { return false }
		index += 1
	}
	return index == len(node.text_style_spans)
}

// semantic_surface_color_role_equal compares the two role variants explicitly;
// a union is not an orderable value and must not be compared with ==.
semantic_surface_color_role_equal :: proc(a, b: Semantic_Surface_Color_Role) -> bool {
	switch a_value in a {
	case Style_Color_Role:
		b_value, ok := b.(Style_Color_Role)
		return ok && a_value == b_value
	case Style_Extension_Color_Role_ID:
		b_value, ok := b.(Style_Extension_Color_Role_ID)
		return ok && a_value == b_value
	}
	return false
}

// semantic_surface_style_equal is exact equality for the retained surface
// sidecar entry copy_node_description writes for this node.
semantic_surface_style_equal :: proc(a, b: Semantic_Surface_Style) -> bool {
	if a.defined != b.defined { return false }
	if !a.defined { return true }
	if !semantic_surface_color_role_equal(a.role, b.role) { return false }
	if a.fill_override_set != b.fill_override_set || !color_equal(a.fill_override, b.fill_override) { return false }
	if a.stroke != b.stroke || a.stroke_placement != b.stroke_placement || a.shape != b.shape { return false }
	if a.material != b.material || a.physical_height != b.physical_height || a.material_group != b.material_group { return false }
	if a.backdrop_effect != b.backdrop_effect || a.shadow != b.shadow { return false }
	if a.gradient.axis != b.gradient.axis ||
	   !semantic_surface_color_role_equal(a.gradient.end_role, b.gradient.end_role) { return false }
	return a.open_top_edge == b.open_top_edge
}

// description_matches_retained is the exact reuse gate. It returns true only
// when applying the pending description would change nothing observable:
// every field copy_node_description would write already holds the pending
// value, and every side effect it could raise is provably already satisfied.
description_matches_retained :: proc(
	rt: ^Runtime,
	node: ^Node,
	d: Description,
	item: Pending_Item,
	next_style_environment: Style_Environment,
	focus_visual: Scroll_Focus_Visual,
) -> bool {
	if rt == nil || node == nil { return false }

	// Rejection order follows mutation frequency, not field layout. A changed
	// node must fail on the first few comparisons so the gate never taxes a
	// high-churn pass: kind and the layout style come first because interactive
	// workloads most often change size/position, then paint inputs, then text.
	if node.kind != d.kind { return false }
	if node.style != d.style || node.placement != d.placement { return false }
	if !color_equal(node.color, d.color) ||
	   node.color_theme_resolved != d.color_theme_resolved ||
	   node.paint_background != d.paint_background { return false }
	if node.label != d.label || node.text != d.text { return false }
	if node.paint_value != d.paint_value ||
	   node.control_value != d.control_value ||
	   node.control_minimum != d.control_minimum ||
	   node.control_maximum != d.control_maximum ||
	   node.control_step != d.control_step { return false }
	if node.key != d.key || node.explicit_key != d.explicit_key { return false }
	if node.tooltip_text != d.tooltip_text || node.tooltip_delay_ms != d.tooltip_delay_ms { return false }
	if node.parent != d.parent { return false }
	if node.icon_id != d.icon_id || node.font != d.font || node.text_style != d.text_style { return false }
	if node.site.file != d.site.file || node.site.component != d.site.component ||
	   node.site.line != d.site.line || node.site.column != d.site.column { return false }
	if node.identity_key != d.identity_key || node.identity_key_u64 != d.identity_key_u64 ||
	   node.identity_key_numeric != d.identity_key_numeric ||
	   node.identity_key_kind != d.identity_key_kind ||
	   node.identity_key_pair != d.identity_key_pair { return false }
	// Spans are compared exactly, not by hash.
	if !description_paint_spans_match(node, d) { return false }
	if !description_style_spans_match(node, d) { return false }
	if node.style_scope_boundary != d.style_scope_boundary ||
	   node.layout_boundary_axes != d.layout_boundary_axes { return false }
	// A style-environment change always carries a changed dependency generation
	// (theme, density, text scale, accent, accessibility). Never reuse across
	// one: the copy path advances generations and invalidates computed styles.
	if node.style_environment != next_style_environment { return false }
	if node.adaptive_owner != d.adaptive_owner ||
	   node.adaptive_alternative != d.adaptive_alternative ||
	   node.adaptive_min_width != d.adaptive_min_width { return false }
	if node.button_content_style != d.button_content_style ||
	   node.button_variant != d.button_variant ||
	   node.button_look != d.button_look ||
	   node.button_presentation != d.button_presentation { return false }
	if node.region_revision != d.region_revision || node.region != d.region { return false }
	if node.text_input_target != d.text_input_target { return false }
	if node.text_menu_suppressed != d.text_menu_suppressed { return false }
	if node.text_field_focus_content != d.text_field_focus_content { return false }
	if node.text_selection_background != d.text_selection_background { return false }
	if node.visual_row_text_node != d.visual_row_text_node ||
	   node.visual_row_position != d.visual_row_position ||
	   !color_equal(node.visual_row_color, d.visual_row_color) ||
	   node.visual_row_enabled != d.visual_row_enabled { return false }
	if node.semantic_id != d.semantic_id { return false }
	if node.drag_source_type != d.drag_source_type || node.drag_source_id != d.drag_source_id ||
	   node.drop_target_type != d.drop_target_type || node.drop_target_id != d.drop_target_id ||
	   node.drop_target_mode != d.drop_target_mode { return false }
	if !file_drag_source_is(rt, node.id, {d.file_drag_paths, d.file_drag_target}) { return false }
	if node.grid_row != d.grid_row || node.grid_column != d.grid_column ||
	   node.grid_row_span != d.grid_row_span || node.grid_column_span != d.grid_column_span ||
	   node.grid_item != d.grid_item ||
	   node.grid_align_x != d.grid_align_x || node.grid_align_y != d.grid_align_y { return false }
	if node.context_menu_bounds != d.context_menu_bounds { return false }
	if node.surface_kind != d.surface_kind || node.surface_interaction != d.surface_interaction ||
	   node.surface_pixel_width != d.surface_pixel_width ||
	   node.surface_pixel_height != d.surface_pixel_height ||
	   node.surface_dpi_scale != d.surface_dpi_scale { return false }
	if node.scroll_offset_y != d.scroll_offset_y || node.scroll_offset_x != d.scroll_offset_x ||
	   node.scroll_content_height_auto != d.scroll_content_height_auto ||
	   node.scroll_content_width_auto != d.scroll_content_width_auto ||
	   node.scroll_content_height != d.scroll_content_height ||
	   node.scroll_viewport_height != d.scroll_viewport_height ||
	   node.scroll_line_height != d.scroll_line_height ||
	   node.scroll_content_width != d.scroll_content_width ||
	   node.scroll_viewport_width != d.scroll_viewport_width ||
	   node.scroll_line_width != d.scroll_line_width ||
	   node.scroll_axes != d.scroll_axes ||
	   node.scroll_axis_behavior != d.scroll_axis_behavior ||
	   node.scrollbar_policy != d.scrollbar_policy ||
	   node.scrollbar_thumb_role != d.scrollbar_thumb_role { return false }
	if node.layout_scroll_offset_y != d.layout_scroll_offset_y ||
	   node.layout_scroll_offset_x != d.layout_scroll_offset_x { return false }
	if node.split_axis != d.split_axis || node.split_min_first != d.split_min_first ||
	   node.split_min_second != d.split_min_second || node.split_owner != d.split_owner ||
	   node.split_handle_size != d.split_handle_size || node.split_hit_size != d.split_hit_size { return false }

	// Derived retained state the copy path recomputes from the description and
	// from runtime-owned interaction state.
	if node.focusable != ((d.focusable || d.text_input_target) && !d.disabled) { return false }
	if node.disabled != d.disabled { return false }
	if node.selected != (d.selected || rt.selected == node.id) { return false }
	if node.text_interaction != (d.text_interaction && d.kind == .Text) { return false }
	if node.text_interaction_show_caret != (node.text_interaction && d.text_interaction_show_caret) { return false }
	if node.text_interaction_anchor != d.text_interaction_anchor ||
	   node.text_interaction_focus != d.text_interaction_focus { return false }
	if !d.text_input_target && (node.text_input_area_set || node.text_input_area != Text_Input_Area{}) { return false }

	// Retained product identities that the copy path would create or release.
	if d.kind == .Custom_Surface {
		if node.surface_resource_generation == 0 { return false }
	} else if node.surface_resource_generation != 0 {
		return false
	}
	if node.text_run_valid && !node_has_text_product(d.kind, d.button_presentation) { return false }
	if !node_has_text_product(d.kind, d.button_presentation) &&
	   (node.composition.active || node.composition_run_valid) { return false }

	// copy_node_description points the drag at the node when it applies a drop
	// position; a non-None expectation must take the copy path for that side
	// effect even though the retained value already matches.
	expected_drop := Drop_Position.None
	if rt.drag.phase == .Dragging && d.drop_target_type == rt.drag.drag_type &&
	   d.drop_target_id == rt.drag.target && rt.drag.target != (Semantic_ID{}) {
		expected_drop = rt.drag.position
	}
	if node.drop_position != expected_drop || expected_drop != .None { return false }

	// A disabled copy path also clears runtime interaction ownership.
	if d.disabled {
		if node.hovered || node.pressed || node.control_pending { return false }
		if rt.drag.phase == .Candidate && rt.drag.source_node == node.id || rt.file_drag.pressed == node.id { return false }
		if rt.focused == node.id || rt.captured_node == node.id ||
		   rt.text_field_selection_owner == node.id || rt.activation_node == node.id { return false }
	}

	// Motion sidecars re-derive presentation from the surface color; a node
	// with a retained motion owner keeps the copy path.
	if _, has_motion := rt.motion_owners[node.id]; has_motion { return false }

	// Style sidecars: compare the retained entries the copy path would write.
	// The per-node flags let the ordinary node skip the sidecar map lookups
	// entirely when neither sidecar is declared.
	if item.semantic_surface_style.defined != node.has_semantic_surface { return false }
	if node.has_semantic_surface {
		previous_surface, has_surface := rt.semantic_surfaces[node.id]
		if !has_surface || !semantic_surface_style_equal(previous_surface, item.semantic_surface_style) { return false }
	}
	if item.visual_part.defined != node.has_visual_part { return false }
	if node.has_visual_part {
		previous_part, has_part := rt.visual_parts[node.id]
		if !has_part || previous_part != item.visual_part { return false }
	}

	// NOTE: the measurement observation is deliberately not consulted here. On
	// an unchanged description its input hash is unchanged, so
	// measure_input_observe would return false and write nothing. An
	// uninitialized observation (revision zero) is harmless: no measurement
	// product can be stale because the description did not change, and the next
	// copy pass initializes it.
	// The scroll-focus presentation policy also folds into paint_hash, so a
	// policy change must take the copy path that recomputes paint_hash and
	// queues paint.
	if rt.scroll_focus_visuals_initialized {
		stored_visual, has_stored := rt.scroll_focus_visuals[node.id]
		expect_stored := focus_visual != .Outline
		if has_stored != expect_stored { return false }
		if has_stored && stored_visual != focus_visual { return false }
	} else if focus_visual != .Outline {
		return false
	}
	return true
}

// apply_description_reuse_tail performs the small, descriptor-dependent part of
// copy_node_description that exact field equality cannot prove: semantic
// publication/removal, restore requests, and idempotent sidecar commits.
apply_description_reuse_tail :: proc(
	rt: ^Runtime,
	node: ^Node,
	d: Description,
	item: Pending_Item,
) {
	// Semantic publication is not part of the retained visual description, so
	// it is always re-derived exactly as the copy path would. Nodes with no
	// role, no published entity, and no explicit semantic id have nothing to
	// publish or remove.
	if item.semantic.role != .None || node.semantic_published || node.semantic_id.namespace != 0 {
		previous_semantic_id := node.semantic_id
		if adaptive_node_has_alternative_ancestor(rt, node.id) && previous_semantic_id != d.semantic_id {
			rt.adaptive_semantic_previous_ids[node.id] = previous_semantic_id
		}
		node.semantic_id = d.semantic_id
		if !adaptive_node_has_alternative_ancestor(rt, node.id) {
			rt.stats.semantic_reuse_sync_attempts += 1
			if semantic_reuse_unchanged(rt, node, item.semantic, previous_semantic_id) {
				rt.stats.semantic_reuse_sync_skipped += 1
			} else {
				semantic_sync_node(rt, node, item.semantic, previous_semantic_id)
			}
		}
		node.semantic_published = item.semantic.role != .None
	}
	if d.region { region_index_add(rt, d.id, d.label) }
	reconcile_set_pointer_hit_shape(rt, d.id, item.pointer_hit_shape)
	grid_tracks_copy_retained(rt, node, item)
	// Exact reuse proves the kind and semantic surface are unchanged, so the
	// computed-style owner is unchanged and there is nothing to drop.
	restore_apply_description_request(rt, node, d)
}

queue_paint :: proc(rt: ^Runtime, id: Node_ID) {
	node, ok := rt.nodes[id]
	if !ok || node.paint_queued { return }
	node.paint_queued = true
	append(&rt.paint_queue, id)
	presentation_output_mark_node_dirty(rt, id)
}

invalidate_interaction_paint :: proc(rt: ^Runtime, id: Node_ID, reason := "interaction visual state changed") {
	node, ok := rt.nodes[id]
	if !ok || !node.active { return }
	dirty_set(&node.dirty, .Paint, true)
	dirty_set(&node.dirty, .Composite, true)
	if len(node.last_reason) > 0 { delete(node.last_reason, rt.persistent_allocator) }
	node.last_reason = owned(reason, rt.persistent_allocator)
	queue_paint(rt, id)
	request_presentation_for_node(rt, id, reason)
	record_trace(rt, .Invalidation, id, reason)
}

mark_layout_ancestors :: proc(rt: ^Runtime, id: Node_ID, changed_axes: Layout_Axes = {.Width, .Height}) {
	if rt == nil || id == 0 { return }
	rt.layout_pending = true
	current := id
	scope_root := Node_ID(0)
	remaining_axes := changed_axes
	record_trace_layout_invalidation(rt, id, Trace_Layout_Reason{kind=.Start, axes=remaining_axes})
	for current != 0 {
		node, ok := rt.nodes[current]
		if !ok { break }
		dirty_set(&node.dirty, .Layout, true)
		dirty_set(&node.dirty, .Composite, true)
		if current != id {
			record_trace_layout_invalidation(rt, current, Trace_Layout_Reason{
				kind=.Propagate,
				origin=id,
				axes=remaining_axes,
			})
		}
		boundary_axes := layout_boundary_stable_axes(node)
		contained_axes := layout_axes_intersection(remaining_axes, boundary_axes)
		if contained_axes != {} {
			remaining_axes = layout_axes_difference(remaining_axes, contained_axes)
			if remaining_axes == {} {
				scope_root = current
				record_trace_layout_invalidation(rt, current, Trace_Layout_Reason{
					kind=.Boundary_Stop,
					axes=contained_axes,
				})
				break
			}
			record_trace_layout_invalidation(rt, current, Trace_Layout_Reason{
				kind=.Boundary_Contains,
				axes=contained_axes,
				remaining_axes=remaining_axes,
			})
		} else {
			for axis in Layout_Axis {
				if axis in remaining_axes && axis in node.layout_boundary_axes && !(axis in boundary_axes) {
					record_trace_layout_invalidation(rt, current, Trace_Layout_Reason{
						kind=.Boundary_Fit_Content,
						rejected_axis=axis,
					})
				}
			}
		}
		current = node.parent
	}
	if scope_root != 0 {
		if root, ok := rt.nodes[scope_root]; ok && !root.layout_root_queued {
			root.layout_root_queued = true
			append(&rt.layout_roots, scope_root)
		}
	}
}

Desired_Children :: struct {
	parent:   Node_ID,
	children: [dynamic]Node_ID,
}

record_frame_reconciled_trace :: proc(rt: ^Runtime) {
	// The trace ring owns a copy, so keep formatting in the runtime's scratch
	// arena instead of growing the caller's ambient temporary allocator.
	reason := fmt.aprintf("frame %d reconciled", rt.stats.frame, allocator=rt.scratch_allocator)
	record_trace(rt, .Reconcile, 0, reason)
}

same_children :: proc(a, b: []Node_ID) -> bool {
	if len(a) != len(b) { return false }
	for i := 0; i < len(a); i += 1 {
		if a[i] != b[i] { return false }
	}
	return true
}

retire_subtree :: proc(rt: ^Runtime, id: Node_ID, desired: map[Node_ID]bool) {
	if desired[id] { return }
	node, ok := rt.nodes[id]
	if !ok { return }
	if node.region { region_index_remove(rt, id, node.label) }
	delete_key(&rt.region_appearance_revisions, id)
	issue248_surface_effect_forget_owner(rt, id)
	issue248_gradient_forget_owner(rt, id)
	motion_retire_owner(rt, id)
	motion_continuity_retire_node(rt, id)
	motion_follow_retire_node(rt, id)
	if len(rt.canvas_followers) > 0 { delete_key(&rt.canvas_followers, id) }
	motion_presence_retire_node(rt, id)
	restore_release_node(rt, id)
	if rt.semantic_focus.owner == id {
		_ = restore_cancel_pending(rt, .Semantic_Focus, id, .Target_Retired)
	}
	if rt.tooltip.target == id { tooltip_dismiss(rt) }
	controlled_text_field_state_clear(rt, id)
	text_history_release(rt, id)
	delete_key(&rt.computed_styles, id)
	delete_key(&rt.scroll_focus_visuals, id)
	delete_key(&rt.list_currents, id)
	if rt.percent_width_sidecar_initialized { delete_key(&rt.percent_width_dependencies, id) }
	if rt.layout_sparse_sidecar_initialized { layout_sparse_forget(rt, id) }
	gpu_surface_image_layers_destroy(rt, id)
	delete_key(&rt.semantic_surfaces, id)
	delete_key(&rt.pointer_hit_shapes, id)
	delete_key(&rt.surface_top_edge_links, id)
	delete_key(&rt.visual_parts, id)
	delete_key(&rt.semantic_tree_orders, id)
	adaptive_semantic_descriptor_delete(rt, id)
	delete_key(&rt.adaptive_semantic_previous_ids, id)
	delete_key(&rt.measure_states, id)
	delete_key(&rt.finalized_geometry, id)
	children := node.children[:]
	for child in children {
		retire_subtree(rt, child, desired)
	}
	if id == rt.activation_node { rt.activation_node = 0 }
	file_drag_forget(rt, id)
	file_drag_source_set(rt, id, {})
	if id == rt.focused { rt.focused = 0 }
	if id == rt.last_hovered {
		rt.last_hovered = 0
		rt.stats.hover_target_transitions += 1
	}
	if id == rt.captured_node {
		if node.kind == .Split_Handle {
			if owner, owner_ok := rt.nodes[node.split_owner]; owner_ok { owner.split_dragging = false }
		}
		rt.captured_node = 0
	}
	if id == rt.text_field_selection_owner { text_field_pointer_selection_cancel(rt) }
	if id == rt.selected { rt.selected = 0 }
	semantic_retire_node(rt, node)
	delete_key(&rt.nodes, id)
	// Paint commands contain only inline values and generation-checked resource
	// handles. Their referenced runs and span storage are owned by the node.
	if node.adaptive_alternative && rt.retained_adaptive_alternative_nodes > 0 {
		rt.retained_adaptive_alternative_nodes -= 1
	}
	delete(node.paint)
	delete(node.children)
	grid_tracks_destroy(node)
	delete(node.surface_samples)
	delete(node.surface_segments)
	delete(node.surface_circles)
	delete(node.surface_rectangles)
	gpu_surface_point_markers_destroy(rt, id)
	gpu_surface_stroke_path_destroy(rt, id)
	gpu_surface_drawing_destroy(rt, id)
	text_run_destroy(&node.text_run)
	clear_text_composition(node, rt.persistent_allocator)
	release_node_strings(node, rt.persistent_allocator)
	persistent_free_object(rt, node)
	rt.stats.nodes_retired += 1
	record_trace(rt, .Retire, id, "retained subtree disappeared")
}

append_order_subtree :: proc(rt: ^Runtime, id: Node_ID) {
	node, ok := rt.nodes[id]
	if !ok || !node.active { return }
	append(&rt.order, id)
	semantic_sync_tree_order(rt, id, u64(len(rt.order)-1))
	for child in node.children {
		append_order_subtree(rt, child)
	}
}

rebuild_order :: proc(rt: ^Runtime, display_order_valid: bool) {
	clear(&rt.order)
	rt.stats.global_work_by_reason[.Semantic_Order_Rebuild] += 1
	for id in rt.top_level {
		append_order_subtree(rt, id)
	}
	rt.stats.adjacency_rebuilds += 1
	if !display_order_valid { rt.composition_rebuild = true }
}

reconcile :: proc(rt: ^Runtime) {
	reconcile_mark := perf_mark_begin()
	previous_focus := rt.focused
	previous_semantic_realized := rt.semantic_focus.realized_node
	previous_semantic_owner := rt.semantic_focus.owner
	focus_lineage := make([dynamic]Node_ID, 0, allocator=rt.scratch_allocator)
	focus_was_in_virtual_list := false
	if previous_focus != 0 {
		current := previous_focus
		for current != 0 {
			append(&focus_lineage, current)
			old, ok := rt.nodes[current]
			if !ok { break }
			if old.kind == .Virtual_List { focus_was_in_virtual_list = true }
			current = old.parent
		}
	}

	// Issue #229 phase 2 structure gate. The applied sequence is exact state:
	// the (kind, id, parent) order of the last reconciled pass. Equality proves
	// every desired child list and the top-level root list are identical to
	// what reconciliation already committed, so retirement, child-list
	// reconciliation, and the order rebuild are all skipped without hashing.
	structure_match := DESCRIPTION_REUSE_ENABLED && len(rt.applied_structure) == len(rt.pending)
	if structure_match {
		for item, index in rt.pending {
			entry := rt.applied_structure[index]
			if entry.kind != item.kind { structure_match = false; break }
			switch item.kind {
			case .Description:
				if entry.id != item.description.id || entry.parent != item.description.parent {
					structure_match = false
				}
			case .Reuse_Subtree:
				if entry.id != item.subtree { structure_match = false }
			}
			if !structure_match { break }
		}
	}
	if structure_match { rt.stats.structure_sequence_matches += 1 }
	// Neighbours are read before anything is retired. An unchanged structure
	// keeps them, so that path captures them only if focus is lost.
	focus_candidates := make([dynamic]Focus_Candidate, 0, allocator=rt.scratch_allocator)
	if previous_focus != 0 && !structure_match { focus_candidates_capture(rt, previous_focus, &focus_candidates) }
	semantic_pass_start_generation := rt.semantic_publication_generation
	rt.semantic_reuse_pass_ready = structure_match && !rt.semantic_reuse_fast_path_disabled &&
		rt.semantic_reuse_clean_generation != 0 && rt.semantic_reuse_clean_generation == semantic_pass_start_generation

	// The desired map is only read by retirement and the percentage-width
	// prune. Both are unreachable when the sequence is exact and no percentage
	// relationship is retained, so an ordinary reuse pass allocates no maps.
	needs_desired := !structure_match ||
		(rt.percent_width_sidecar_initialized && len(rt.percent_width_dependencies) > 0)
	desired: map[Node_ID]bool
	if needs_desired { desired = make(map[Node_ID]bool, allocator=rt.scratch_allocator) }
	reused_roots: map[Node_ID]bool
	buckets: [dynamic]Desired_Children
	bucket_indices: map[Node_ID]int
	if !structure_match {
		reused_roots = make(map[Node_ID]bool, allocator=rt.scratch_allocator)
		buckets = make([dynamic]Desired_Children, 0, allocator=rt.scratch_allocator)
		bucket_indices = make(map[Node_ID]int, allocator=rt.scratch_allocator)
		for &item in rt.pending {
			switch item.kind {
			case .Description:
				d := &item.description
				if needs_desired { desired[d.id] = true }
				index, exists := bucket_indices[d.parent]
				if !exists {
					append(&buckets, Desired_Children{d.parent, make([dynamic]Node_ID, 0, allocator=rt.scratch_allocator)})
					index = len(buckets)-1
					bucket_indices[d.parent] = index
				}
				append(&buckets[index].children, d.id)
			case .Reuse_Subtree:
				reused_roots[item.subtree] = true
			}
		}
	}

	if !structure_match {
		motion_presence_begin(rt, desired, reused_roots)
	}
	motion_travel_begin(rt, desired, reused_roots, structure_match)

	// Explicit descriptions are the only nodes whose application-facing
	// description is revisited. Descendants under a reuse marker are not
	// touched; their retained hierarchy remains authoritative.
	for &item in rt.pending {
		if item.kind != .Description { continue }
		d := &item.description
		layout_percent_width_commit_description(rt, d^, item)
		focus_visual := Scroll_Focus_Visual.Outline
		if d.kind == .Scroll_Region { focus_visual = rt.pending_scroll_focus_visuals[d.id] }
		rt.stats.reconcile_nodes_visited += 1
		rt.stats.stage_visits[.Reconcile] += 1
		node, exists := rt.nodes[d.id]
		// Whether the previous description made this node a region: only those
		// nodes can own a region appearance revision to drop.
		prior_region := exists && node.region
		if !exists {
			node = new(Node, allocator=rt.persistent_allocator)
			node.id = d.id
			node.display_index = -1
			node.hit_bounds = {}
			node.children = make([dynamic]Node_ID, 0, allocator=rt.persistent_allocator)
			node.paint = make([dynamic]Paint_Command, 0, allocator=rt.persistent_allocator)
			node.surface_samples = make([dynamic]f32, 0, allocator=rt.persistent_allocator)
			node.surface_segments = make([dynamic]GPU_Surface_Line_Segment, 0, allocator=rt.persistent_allocator)
			node.surface_circles = make([dynamic]GPU_Surface_Filled_Circle, 0, allocator=rt.persistent_allocator)
			node.surface_rectangles = make([dynamic]GPU_Surface_Filled_Rectangle, 0, allocator=rt.persistent_allocator)
			rt.nodes[d.id] = node
			rt.stats.nodes_created += 1
			hash_mark := perf_mark_begin()
			next_style_environment := style_environment_with_accessibility(d.style_environment, item.accessibility)
			style_changes := style_environment_changed_domains_for_node(rt, node, d.style, node.style_environment, next_style_environment)
			perf_add_mark(rt, .Reconcile_Hash, hash_mark)
			copy_mark := perf_mark_begin()
			copy_node_description(rt, node, d^, item.semantic, item.semantic_surface_style, item.visual_part,
				next_style_environment, style_changes)
			if d.region { region_index_add(rt, d.id, d.label) }
			reconcile_set_pointer_hit_shape(rt, d.id, item.pointer_hit_shape)
			grid_tracks_copy_retained(rt, node, item)
			perf_add_mark(rt, .Reconcile_Copy, copy_mark)
			hash_mark = perf_mark_begin()
			node.description_hash = description_hash(d^, item.semantic_surface_style, item.visual_part, item.accessibility)
			node.layout_hash = layout_percent_width_pending_hash(rt, d^, item)
			rt.measure_states[d.id] = Measure_State{
				input_hash=measure_input_hash(d^),
				input_revision=1,
				parent_layout_dependencies={.Width, .Height},
			}
			node.paint_hash = paint_hash(d^, node.description_hash, focus_visual)
			perf_add_mark(rt, .Reconcile_Hash, hash_mark)
			mark_dirty(node, "new retained node", true, true, true, true, rt.persistent_allocator)
			layout_measure_mark_dirty(rt, node)
			queue_paint(rt, d.id)
			mark_layout_ancestors(rt, d.id)
			frontier_note_changed(rt, .Description, d.id)
			if rt.stale_probe != nil { stale_probe_note_added(rt, node) }
			record_trace(rt, .Reconcile, d.id, "new retained node")
		} else {
			hash_mark := perf_mark_begin()
			next_style_environment := style_environment_with_accessibility(d.style_environment, item.accessibility)
			// Issue #229 phase 2 exact reuse gate. A match proves the pending
			// description already equals the retained description, so hashing,
			// copying, dirty marking, measure observation, layout ancestor
			// propagation, paint queueing, and the text-run decision would all
			// write identical values or raise no side effect. The comparison is
			// exact, so it cannot be defeated by a hash collision.
			if DESCRIPTION_REUSE_ENABLED && description_matches_retained(rt, node, d^, item, next_style_environment, focus_visual) {
				perf_add_mark(rt, .Reconcile_Hash, hash_mark)
				apply_description_reuse_tail(rt, node, d^, item)
				rt.stats.descriptions_reused += 1
				rt.stats.descriptions_retained_match += 1
			} else {
				new_desc_hash := description_hash(d^, item.semantic_surface_style, item.visual_part, item.accessibility)
				new_layout_hash := layout_percent_width_pending_hash(rt, d^, item)
				new_measure_input_hash := measure_input_hash(d^)
				new_paint_hash := paint_hash(d^, new_desc_hash, focus_visual)
				was_selected := node.selected
				description_changed := node.description_hash != new_desc_hash
				measure_state := rt.measure_states[d.id]
				measurement_changed := measure_state.input_revision == 0 || measure_state.input_hash != new_measure_input_hash
				style_changes := style_environment_changed_domains_for_node(rt, node, d.style, node.style_environment, next_style_environment)
				style_stages := style_domains_dirty_stages(style_changes)
				layout_changed := node.layout_hash != new_layout_hash || Dirty_Stage.Layout in style_stages
				measurement_changed = measurement_changed || Dirty_Stage.Measure in style_stages
				paint_changed := node.paint_hash != new_paint_hash || Dirty_Stage.Paint in style_stages
				composite_changed := Dirty_Stage.Composite in style_stages
				if rt.stale_probe != nil && (description_changed || layout_changed || paint_changed) {
					stale_probe_note_changed(rt, node, d^, style_changes != {})
				}
				perf_add_mark(rt, .Reconcile_Hash, hash_mark)
				// Region index ownership follows the retained region flag and label.
				// copy_node_description releases the old label when it changes, so a
				// soon-to-change label is copied into scratch before that happens.
				copy_mark := perf_mark_begin()
				was_region := node.region
				label_changed := was_region && node.label != d.label
				old_label := node.label
				if label_changed { old_label = owned(old_label, rt.scratch_allocator) }
				copy_node_description(rt, node, d^, item.semantic, item.semantic_surface_style, item.visual_part,
					next_style_environment, style_changes)
				if d.region {
					region_index_add(rt, d.id, d.label)
					if label_changed { region_index_remove(rt, d.id, old_label) }
				} else if was_region {
					region_index_remove(rt, d.id, old_label)
				}
				reconcile_set_pointer_hit_shape(rt, d.id, item.pointer_hit_shape)
				grid_tracks_copy_retained(rt, node, item)
				if was_selected != node.selected {
					visual_part_invalidate_dependents(rt, d.id, "visual part owner selection changed")
				}
				perf_add_mark(rt, .Reconcile_Copy, copy_mark)
				hash_mark = perf_mark_begin()
				node.description_hash = new_desc_hash
				node.layout_hash = new_layout_hash
				_ = measure_input_observe(rt, d.id, new_measure_input_hash)
				node.paint_hash = new_paint_hash
				perf_add_mark(rt, .Reconcile_Hash, hash_mark)
				reason := "description reused"
				if description_changed { reason = "description changed" }
				if description_changed { frontier_note_changed(rt, .Description, d.id) }
				mark_dirty(node, reason, description_changed, layout_changed, paint_changed || layout_changed, composite_changed, rt.persistent_allocator)
				if measurement_changed { layout_measure_mark_dirty(rt, node) }
				if layout_changed { mark_layout_ancestors(rt, d.id) }
				if description_changed || layout_changed || paint_changed {
					queue_paint(rt, d.id)
					record_trace(rt, .Reconcile, d.id, reason)
				} else {
					rt.stats.descriptions_reused += 1
				}
			}
		}
		// Commit only explicitly described nodes. Reused descendants retain their
		// policy; omission on a new description (or a kind change) restores Outline.
		if rt.scroll_focus_visuals_initialized {
			if focus_visual == .Outline { delete_key(&rt.scroll_focus_visuals, d.id) }
			else { rt.scroll_focus_visuals[d.id] = focus_visual }
		}
		if d.kind == .Scroll_Region { virtual_list_current_commit(rt, d.id) }
		node.active = true
		node.present = adaptive_default_presentation(rt, node.id)
		if d.region {
			node.region_cached = true
			rt.region_appearance_revisions[d.id] = item.region_appearance_revision
		} else {
			node.region_cached = false
			if prior_region { delete_key(&rt.region_appearance_revisions, d.id) }
		}
	}
	if desired != nil { layout_percent_width_prune_explicit(rt, desired) }
	layout_percent_width_update_retained(rt)
	layout_percent_width_pending_clear(rt)
	clear(&rt.pending_scroll_focus_visuals)
	clear(&rt.pending_list_currents)
	structure_mark := perf_mark_begin()

	structure_changed := false
	display_order_valid := len(rt.order) > 0 && !rt.composition_rebuild
	if !structure_match {
		desired_roots: []Node_ID
		if root_index, exists := bucket_indices[0]; exists { desired_roots = buckets[root_index].children[:] }
		if !same_children(rt.top_level[:], desired_roots) {
			display_order_valid = display_order_valid && display_permute_siblings(rt, rt.top_level[:], desired_roots)
			for id in rt.top_level {
				if !desired[id] {
					if rt.stale_probe != nil { stale_probe_note_removed(rt, id) }
					retire_subtree(rt, id, desired)
				}
			}
			clear(&rt.top_level)
			for id in desired_roots { append(&rt.top_level, id) }
			structure_changed = true
		}

		// Reconcile only the direct child list of explicitly described parents.
		// A reused region is an atomic unit here, so its descendants do not enter
		// this loop.
		processed_parents := make(map[Node_ID]bool, allocator=rt.scratch_allocator)
		for &item in rt.pending {
			if item.kind != .Description { continue }
			parent_id := item.description.id
			if processed_parents[parent_id] || reused_roots[parent_id] { continue }
			processed_parents[parent_id] = true
			parent, ok := rt.nodes[parent_id]
			if !ok { continue }
			wanted: []Node_ID
			if index, exists := bucket_indices[parent_id]; exists { wanted = buckets[index].children[:] }
			if !same_children(parent.children[:], wanted) {
				display_order_valid = display_order_valid && display_permute_siblings(rt, parent.children[:], wanted)
				if rt.stale_probe != nil { stale_probe_note_children(rt, parent, wanted) }
				for old_child in parent.children {
					if !desired[old_child] { retire_subtree(rt, old_child, desired) }
				}
				clear(&parent.children)
				for child in wanted { append(&parent.children, child) }
				// Child membership and order are layout inputs. Mark this parent and
				// its ancestors so retained layout cannot preserve stale positions
				// after keyed reorder, insertion, or removal.
				dirty_set(&parent.dirty, .Layout, true)
				dirty_set(&parent.dirty, .Composite, true)
				mark_layout_ancestors(rt, parent_id)
				structure_changed = true
			}
		}
		delete(processed_parents)
		delete(reused_roots)
		delete(bucket_indices)
		for bucket in buckets { delete(bucket.children) }
		delete(buckets)
		// The applied sequence is the exact evidence the next pass compares.
		clear(&rt.applied_structure)
		for &item in rt.pending {
			entry := Applied_Structure_Entry{kind=item.kind}
			switch item.kind {
			case .Description:
				entry.id = item.description.id
				entry.parent = item.description.parent
			case .Reuse_Subtree:
				entry.id = item.subtree
			}
			append(&rt.applied_structure, entry)
		}
	}
	if desired != nil { delete(desired) }

	if structure_changed || len(rt.order) == 0 {
		rebuild_order(rt, display_order_valid)
	}
	perf_add_mark(rt, .Structure_Diff, structure_mark)

	if previous_focus != 0 {
		if structure_match && !focus_candidate_is_valid(rt, previous_focus) {
			focus_candidates_capture(rt, previous_focus, &focus_candidates)
		}
		// Scrolling retires virtual rows. A neighbour is no better a home for
		// focus than the row that scrolled away, so only an ancestor keeps it.
		if _, retained := rt.nodes[previous_focus]; !retained && focus_was_in_virtual_list {
			focus_candidates_keep_ancestors(&focus_candidates)
		}
		if focus_candidate_is_valid(rt, previous_focus) {
			rt.focused = previous_focus
		} else {
			rt.focused = 0
			if previous_focus == previous_semantic_realized && previous_semantic_owner != 0 {
				owner_in_lineage := false
				for ancestor in focus_lineage {
					if ancestor == previous_semantic_owner { owner_in_lineage = true; break }
				}
				if owner_in_lineage && focus_candidate_is_valid(rt, previous_semantic_owner) {
					rt.focused = previous_semantic_owner
				}
			}
			if rt.focused == 0 {
				rt.focused = focus_fallback(rt, focus_candidates[:], !focus_was_in_virtual_list)
			}
			if rt.focused != previous_focus {
				record_trace(rt, .Focus, rt.focused, "focused node disappeared; deterministic fallback")
			}
		}
	}
	if rt.focused != 0 {
		if !focus_candidate_is_valid(rt, rt.focused) {
			rt.focused = focus_fallback(rt, focus_candidates[:], !focus_was_in_virtual_list)
		}
	}
	modal_focus_reconcile(rt, focus_lineage[:], focus_candidates[:], focus_was_in_virtual_list)
	if rt.context_menu.open && rt.context_menu.focus_initial_pending {
		if id := context_menu_focus_edge(rt); id != 0 { _ = context_menu_set_focus(rt, id) }
		rt.context_menu.focus_initial_pending = false
	}
	if rt.focused != previous_focus {
		// The old focus owner may have been retired during reconciliation. The
		// new owner still needs an interaction repaint so a fallback caret or
		// focus decoration appears on the very next frame.
		invalidate_interaction_paint(rt, previous_focus, "focus visual state changed")
		invalidate_interaction_paint(rt, rt.focused, "focus visual state changed")
	}
	if rt.semantic_focus.owner != 0 {
		owner, owner_ok := rt.nodes[rt.semantic_focus.owner]
		if !owner_ok || !owner.active {
			_ = restore_cancel_pending(rt, .Semantic_Focus, rt.semantic_focus.owner, .Target_Retired)
			rt.semantic_focus.owner = 0
		}
	}
	semantic_mark := perf_mark_begin()
	refresh_semantic_focus_realization(rt)
	semantic_keyboard_focus_refresh(rt)
	perf_add_mark(rt, .Semantic_Sync, semantic_mark)

	measure_mark := perf_mark_begin()
	layout_measure_retained_dirty_nodes(rt)
	perf_add_mark(rt, .Measure, measure_mark)
	layout_mark := perf_mark_begin()
	layout_tree(rt)
	restore_resolve_after_layout(rt)
	perf_add_mark(rt, .Layout, layout_mark)
	semantic_mark = perf_mark_begin()
	adaptive_semantics_sync_descriptions(rt)
	refresh_semantic_focus_realization(rt)
	semantic_keyboard_focus_refresh(rt)
	semantic_prune_touched_collections(rt)
	canvas_targets_commit(rt)
	semantic_commit(rt)
	// A pass that changed no publication resolved every parent under one
	// publication state; the next structure-matching pass may rely on it.
	rt.semantic_reuse_clean_generation = 0
	if rt.semantic_publication_generation == semantic_pass_start_generation {
		rt.semantic_reuse_clean_generation = semantic_pass_start_generation
	}
	rt.semantic_reuse_pass_ready = false
	perf_add_mark(rt, .Semantic_Sync, semantic_mark)
	// Continuity compares this solve with the previous one before explicit
	// intents, which may then retarget from the displaced presentation.
	motion_continuity_sync(rt, commit=true)
	motion_travel_sync(rt) // reads the cuts that presence clears
	gpu_surface_drawings_note_cuts(rt) // likewise
	motion_presence_sync(rt)
	// Declarative motion is applied only after the complete current subtree has
	// been reconciled, so Reveal can enforce its decorative-only contract and
	// initial presentation is included in this frame's paint output.
	motion_intent_requests_apply(rt)
	motion_follow_sync(rt, commit=true)
	gpu_surface_drawings_commit(rt)
	gpu_surface_drawings_resolve(rt, described=true)
	canvas_followers_sync(rt, commit=true)
	when LAYOUT_OVERFLOW_DIAGNOSTICS_ENABLED { layout_overflow_audit(rt) }
	update_paint(rt)
	clear(&rt.scroll_visibility_requests)
	rt.frame_open = false
	// Preserve application invalidations raised while this description was
	// open, in addition to follow-up work caused by changed scroll geometry.
	rt.invalidated = rt.invalidated || rt.scroll_geometry_changed
	rt.scroll_geometry_changed = false
	rt.virtual_viewport_changed = false
	// This description already observed the final geometry-surface bounds.
	rt.geometry_surface_bounds_changed = false
	finalize_mark := perf_mark_begin()
	presentation_outputs_prune_retired_roots(rt)
	published := presentation_publish_if_needed(rt)
	perf_add_mark(rt, .Finalize, finalize_mark)
	rt.stats.frame += 1
	delete(focus_lineage)
	when REGION_INDEX_VALIDATION_ENABLED {
		if !region_index_is_consistent(rt) {
			append_diagnostic(rt, "region index disagreed with retained region nodes after reconciliation.\nSuggestion: report this as an Alicorn runtime defect; region entries are owned by reconciliation and retirement.")
		}
	}
	record_frame_reconciled_trace(rt)
	if published { note_submission_cause(rt, rt.frame_cause) }
	if rt.invalidated { note_pending_work_cause(rt, rt.frame_cause) }
	frontier_note_cause_end(rt, rt.frame_cause)
	rt.frame_cause = Cause_Context{}
	perf_add_mark(rt, .Reconcile, reconcile_mark)
}

end_presentation_frame :: proc(ui: ^UI) {
	rt := ui.runtime
	if !rt.frame_open || rt.invalidated {
		return
	}
	// Interaction-only frames do not have descriptions to reconcile. Existing
	// child adjacency remains authoritative; pending retained layout and paint
	// work are flushed without rerunning application code.
	if rt.layout_pending {
		layout_mark := perf_mark_begin()
		layout_tree(rt)
		motion_continuity_sync(rt, commit=false)
		motion_follow_sync(rt, commit=false)
		perf_add_mark(rt, .Layout, layout_mark)
	}
	// Retained layout can change the selected adaptive branch. Publish those
	// semantic rebindings and bounds in the same frame as its new presentation.
	semantic_mark := perf_mark_begin()
	refresh_semantic_focus_realization(rt)
	semantic_keyboard_focus_refresh(rt)
	semantic_commit(rt)
	perf_add_mark(rt, .Semantic_Sync, semantic_mark)
	gpu_surface_drawings_resolve(rt, described=false)
	canvas_followers_sync(rt, commit=false)
	when LAYOUT_OVERFLOW_DIAGNOSTICS_ENABLED { layout_overflow_audit(rt) }
	update_paint(rt)
	rt.frame_open = false
	rt.invalidated = rt.virtual_viewport_changed || rt.geometry_surface_bounds_changed
	rt.virtual_viewport_changed = false
	rt.scroll_geometry_changed = false
	rt.geometry_surface_bounds_changed = false
	// Settling focus can ask for another frame, so publish this one first.
	finalize_mark := perf_mark_begin()
	presentation_outputs_prune_retired_roots(rt)
	published := presentation_publish_if_needed(rt)
	described_focus_settle(rt)
	perf_add_mark(rt, .Finalize, finalize_mark)
	rt.stats.frame += 1
	record_trace(rt, .Composite, 0, "retained presentation frame flushed")
	if published { note_submission_cause(rt, rt.frame_cause) }
	if rt.invalidated { note_pending_work_cause(rt, rt.frame_cause) }
	frontier_note_cause_end(rt, rt.frame_cause)
	rt.frame_cause = Cause_Context{}
	perf_finish_description(rt)
}

destroy_runtime :: proc(rt: ^Runtime) {
	when LAYOUT_OVERFLOW_DIAGNOSTICS_ENABLED { layout_overflow_destroy(rt) }
	motion_presence_destroy(rt)
	motion_travel_destroy(rt)
	text_field_clipboard_cancel(rt)
	text_history_destroy(rt)
	if rt.drag_preview.ready { text_run_destroy(&rt.drag_preview.run) }
	if len(rt.drag_preview.commands) > 0 { delete(rt.drag_preview.commands) }
	if len(rt.drag_preview.spans) > 0 { delete(rt.drag_preview.spans) }
	if rt.tooltip.run_ready { text_run_destroy(&rt.tooltip.run) }
	for _, node in rt.nodes {
		delete(node.paint)
		delete(node.children)
		grid_tracks_destroy(node)
		delete(node.surface_samples)
		delete(node.surface_segments)
		delete(node.surface_circles)
		delete(node.surface_rectangles)
		text_run_destroy(&node.text_run)
		clear_text_composition(node, rt.persistent_allocator)
		release_node_strings(node, rt.persistent_allocator)
		persistent_free_object(rt, node)
	}
	delete(rt.nodes)
	delete(rt.region_appearance_revisions)
	delete(rt.staged_controls)
	delete(rt.regions_awaiting_input)
	issue248_surface_effects_destroy(rt)
	issue248_gradients_destroy(rt)
	for _, entry in rt.region_nodes {
		delete(entry.nodes)
		if len(entry.label) > 0 { delete(entry.label, rt.persistent_allocator) }
	}
	delete(rt.region_nodes)
	host_text_runs_destroy(rt)
	delete(rt.drag_preview_modes)
	delete(rt.drag_tracking_options)
	for _, source in rt.file_drag_sources { delete(source.paths, rt.persistent_allocator) }
	delete(rt.file_drag_sources)
	if rt.motion_owners != nil {
		for _, owner in rt.motion_owners {
			if owner.style_transition != nil {
				persistent_free_object(rt, owner.style_transition)
			}
		}
		delete(rt.motion_owners)
	}
	if rt.motion_diagnostics != nil { free(rt.motion_diagnostics, allocator=rt.persistent_allocator) }
	for _, state in rt.controlled_text_fields {
		if len(state.model_text) > 0 { delete(state.model_text, rt.persistent_allocator) }
	}
	delete(rt.controlled_text_fields)
	delete(rt.interaction_scopes)
	delete(rt.pending_interaction_scopes)
	delete(rt.interaction_events)
	delete(rt.interaction_semantic_actions)
	delete(rt.interaction_after_frame)
	modal_focus_destroy(rt)
	delete(rt.dispatching_after_frame)
	for _, state in rt.restore_controls { persistent_free_object(rt, state) }
	delete(rt.restore_controls)
	delete(rt.measure_states)
	when MEASURE_REQUEST_TRACE_ENABLED { delete(rt.measure_request_trace.Events) }
	layout_percent_width_destroy(rt)
	layout_sparse_destroy(rt)
	delete(rt.measure_queue)
	delete(rt.finalized_geometry)
	delete(rt.computed_styles)
	delete(rt.semantic_surfaces)
	delete(rt.pointer_hit_shapes)
	delete(rt.surface_top_edge_links)
	delete(rt.visual_parts)
	for _, &entity in rt.semantic_entities { semantic_entity_strings_destroy(&entity, rt.persistent_allocator) }
	delete(rt.semantic_entities)
	delete(rt.semantic_tree_orders)
	for _, &descriptor in rt.adaptive_semantic_descriptors { adaptive_semantic_descriptor_destroy(rt, &descriptor) }
	delete(rt.adaptive_semantic_descriptors)
	delete(rt.adaptive_semantic_previous_ids)
	delete(rt.semantic_pending_changed)
	delete(rt.semantic_pending_added)
	delete(rt.semantic_pending_structure)
	delete(rt.semantic_pending_removed)
	delete(rt.semantic_last_changed)
	delete(rt.semantic_last_removed)
	delete(rt.semantic_collection_touched)
	for event in rt.semantic_requests {
		if len(event.text_value) > 0 { delete(event.text_value, rt.persistent_allocator) }
	}
	delete(rt.semantic_requests)
	delete(rt.order)
	delete(rt.top_level)
	delete(rt.pending)
	delete(rt.applied_structure)
	delete(rt.scroll_focus_visuals)
	delete(rt.pending_scroll_focus_visuals)
	delete(rt.list_currents)
	delete(rt.pending_list_currents)
	delete(rt.field_rows)
	delete(rt.motion_intent_requests)
	delete(rt.motion_intent_request_indices)
	motion_continuity_destroy(rt)
	motion_follow_destroy(rt)
	delete(rt.scroll_visibility_requests)
	delete(rt.seen)
	delete(rt.identity_scopes)
	if rt.source_hash_memo != nil { free(rt.source_hash_memo, rt.persistent_allocator); rt.source_hash_memo = nil }
	delete(rt.grid_pending_scopes)
	delete(rt.stack)
	delete(rt.identity_stack)
	delete(rt.identity_labels)
	delete(rt.identity_key_u64)
	delete(rt.identity_key_numeric)
	delete(rt.identity_key_kind)
	delete(rt.identity_key_pair)
	for &theme in rt.style_themes {
		style_theme_owned_destroy(&theme, rt.persistent_allocator)
	}
	delete(rt.style_themes)
	button_looks_destroy(rt)
	delete(rt.style_theme_appearance_generations)
	delete(rt.style_materials)
	delete(rt.style_scope_stack)
	delete(rt.adaptive_description_scopes)
	delete(rt.layout_roots)
	delete(rt.layout_visit_probe)
	delete(rt.motion_composition_roots)
	delete(rt.paint_queue)
	when APP_MUTATION_DIAGNOSTICS_ENABLED {
		for entry in rt.application_mutation_tracking.entries {
			if len(entry.domain) > 0 { delete(entry.domain, rt.persistent_allocator) }
			if len(entry.reason) > 0 { delete(entry.reason, rt.persistent_allocator) }
		}
		delete(rt.application_mutation_tracking.entries)
	}
	for entry in rt.trace.events { if entry.reason_owned && len(entry.reason) > 0 { delete(entry.reason, rt.persistent_allocator) } }
	delete(rt.trace.events)
	for entry in rt.actions {
		if entry.name_owned && len(entry.descriptor.name) > 0 { delete(entry.descriptor.name, rt.persistent_allocator) }
		if entry.label_owned && len(entry.descriptor.label) > 0 { delete(entry.descriptor.label, rt.persistent_allocator) }
	}
	delete(rt.actions)
	delete(rt.display)
	delete(rt.display_target)
	delete(rt.presentation_outputs)
	for _, image in rt.images { delete(image.rgba8, image.allocator) }
	delete(rt.images)
	for _, layers in rt.gpu_surface_images { delete(layers) }
	delete(rt.gpu_surface_images)
	for _, markers in rt.gpu_surface_point_markers { delete(markers) }
	delete(rt.gpu_surface_point_markers)
	for _, path in rt.gpu_surface_stroke_paths { delete(path.points) }
	delete(rt.gpu_surface_stroke_paths)
	gpu_surface_drawing_shutdown(rt)
	text_engine_destroy(&rt.text_engine)
	if rt.scratch_arena != nil {
		mem.dynamic_arena_destroy(rt.scratch_arena)
		free(rt.scratch_arena, allocator=rt.persistent_allocator)
		rt.scratch_arena = nil
	}
	if rt.scratch_allocator_state != nil {
		free(rt.scratch_allocator_state, allocator=rt.persistent_allocator)
		rt.scratch_allocator_state = nil
	}
	if len(rt.last_invalidation_reason) > 0 { delete(rt.last_invalidation_reason, rt.persistent_allocator) }
	if len(rt.diagnostic) > 0 { delete(rt.diagnostic, rt.persistent_allocator) }
	hard_errors_destroy(rt)
	if rt.persistent_allocator_state != nil {
		free(rt.persistent_allocator_state, allocator=rt.persistent_backing_allocator)
		rt.persistent_allocator_state = nil
	}
	// The runtime has released every retained allocation by this point. The
	// allocator wrapper cannot always reconstruct exact resize deltas from an
	// arbitrary backing allocator, so close the per-runtime requested-byte
	// lifetime explicitly at the ownership boundary.
	if rt.allocation_stats != nil {
		rt.allocation_stats.persistent_requested_bytes_live = 0
	}
	if rt.allocation_stats_owned && rt.allocation_stats != nil {
		free(rt.allocation_stats, allocator=rt.persistent_backing_allocator)
	}
	rt.allocation_stats = nil
}

// end_frame completes the open description: it reconciles, lays out, paints, and
// runs ui.after_frame work. It returns false when nothing was laid out, because
// no frame was open or because the description delivered input and was
// discarded (see description_turn.odin). A host skips on_after_frame then.
end_frame :: proc(ui: ^UI) -> (laid_out: bool) {
	if !ui.runtime.frame_open {
		return false
	}
	// Checked before the scope errors below: a handler that returned early left
	// scopes open in output nobody will see.
	if description_doomed(ui.runtime) {
		description_discard(ui.runtime)
		return false
	}
	if len(ui.runtime.style_scope_stack) != 0 {
		append_diagnostic(ui.runtime, "unbalanced style environment scope at end_frame")
		clear(&ui.runtime.style_scope_stack)
	}
	if len(ui.runtime.adaptive_description_scopes) != 0 {
		append_diagnostic(ui.runtime, "unbalanced adaptive owner or alternative scope at end_frame")
		clear(&ui.runtime.adaptive_description_scopes)
	}
	font_rejections_trace(ui.runtime)
	style_environment_reset(ui.runtime)
	if len(ui.runtime.stack) != 0 || len(ui.runtime.identity_stack) != 0 {
		append_diagnostic(ui.runtime, "unbalanced container or identity scope at end_frame")
		clear(&ui.runtime.stack)
		clear(&ui.runtime.identity_stack)
		clear(&ui.runtime.identity_labels)
		clear(&ui.runtime.identity_key_u64)
		clear(&ui.runtime.identity_key_numeric)
		clear(&ui.runtime.identity_key_kind)
		clear(&ui.runtime.identity_key_pair)
	}
	// Toasts paint above ordinary content but below anchored menus such as
	// Select. Describing them first also gives the popup input layer precedence
	// where the two overlays overlap.
	notice_overlay_describe(ui)
	select_overlay_describe(ui)
	text_menu_overlay_describe(ui)
	if ui.runtime.context_menu.open && !ui.runtime.context_menu.described {
		context_menu_close_internal(ui.runtime, false)
	}
	// Overlays described above can deliver input too.
	if description_doomed(ui.runtime) { description_discard(ui.runtime); return false }
	reconcile(ui.runtime)
	for source_id in ui.runtime.drag_preview_modes {
		node, found := ui.runtime.nodes[source_id]
		if !found || node == nil || !node.active || node.drag_source_type == Drag_Type(0) {
			delete_key(&ui.runtime.drag_preview_modes, source_id)
		}
	}
	for source_id in ui.runtime.drag_tracking_options {
		node, found := ui.runtime.nodes[source_id]
		if !found || node == nil || !node.active || node.drag_source_type == Drag_Type(0) {
			delete_key(&ui.runtime.drag_tracking_options, source_id)
		}
	}
	// A controlled-field submit belongs to the next application description.
	// If its node was omitted or reused without being called, expire it here.
	for id, &state in ui.runtime.controlled_text_fields {
		if state.submit_pending && !ui.runtime.description_turn.withheld {
			state.submit_pending = false
		}
	}
	// An unconsumed activation expires with this application description. This
	// also covers controls that disappeared before their event could be read.
	// How a file drag ended is the same kind of event.
	if !ui.runtime.description_turn.withheld {
		ui.runtime.activation_node = 0
		ui.runtime.file_drag.ended, ui.runtime.file_drag.outcome = 0, .None
	}
	if ui.runtime.context_menu.dismissed {
		if node, ok := ui.runtime.nodes[ui.runtime.context_menu.overlay]; !ok || !node_is_presentation_active(ui.runtime, ui.runtime.context_menu.overlay) {
			ui.runtime.context_menu.dismissed = false
			ui.runtime.context_menu.overlay = 0
			ui.runtime.context_menu.panel = 0
		}
	}	// The modal or menu that held notices back is still in the retained tree
	// while the description that closes it runs. Once it has gone, describe
	// again so the waiting notices appear.
	if ui.runtime.notice_overlay_withheld && !notice_overlay_is_suppressed(ui.runtime) {
		ui.runtime.notice_overlay_withheld = false
		invalidate_window(ui.runtime, "overlay closed over waiting notices")
	}

	// Edits from here on are answered by the next description.
	ui.runtime.text_history.described += 1
	region_input_end(ui.runtime)
	interaction_scopes_publish(ui.runtime)
	callbacks_ran := interaction_after_frame_dispatch(ui.runtime)
	described_focus_settle(ui.runtime)
	modal_focus_settled(ui.runtime)
	hard_error_frame_completed(ui.runtime)
	perf_finish_description(ui.runtime)
	description_complete(ui.runtime, callbacks_ran)
	return true
}
