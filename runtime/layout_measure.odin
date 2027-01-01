package alicorn

import "core:math"
import "core:fmt"
import "core:mem"

layout_measure_mark_dirty :: proc(rt: ^Runtime, node: ^Node) {
	if node == nil { return }
	dirty_set(&node.dirty, .Measure, true)
	if rt == nil || node.measure_queued { return }
	state, exists := rt.measure_states[node.id]
	// A node without a prior parent-provided constraint key cannot be measured
	// until layout visits it. Keep the dirty bit; the parent layout pass owns
	// its first measurement and will establish the cache key.
	if !exists || !state.cache_key.valid { return }
	rt.measure_queue_sequence += 1
	if rt.measure_queue_sequence == 0 { rt.measure_queue_sequence = 1 }
	node.measure_queue_generation = rt.measure_queue_sequence
	node.measure_queued = true
	append(&rt.measure_queue, Measure_Queue_Entry{node.id, node.measure_queue_generation, state.result.size})
}

// Runtime text edits bypass the ordinary description comparison that advances
// measurement input revisions. Keep the retained text field's measurement key
// in step with its new value so a dirty measure cannot reuse geometry shaped
// from the previous string.
layout_measure_runtime_text_changed :: proc(rt: ^Runtime, node: ^Node) {
	if rt == nil || node == nil || node.kind != .Text_Field { return }
	description := Description{
		kind=node.kind,
		text=node.text,
		style=node.style,
		font=node.font,
		text_style=node.text_style,
		text_style_spans=node.text_style_spans[:],
	}
	_ = measure_input_observe(rt, node.id, measure_input_hash(description))
}

// The first geometry experiment uses 1/1024 logical units. This is not a
// public ABI choice: f32 input precision dominates at large coordinates, so
// the conformance tests compare coarser/finer scales and report round-trip
// error before this policy is treated as stable.
LAYOUT_UNIT_SCALE :: f32(1024)
LAYOUT_UNIT_LIMIT :: f32(1 << 50)

layout_round_nearest :: proc(value: f32) -> f32 {
	if value < 0 { return -math.floor(-value+0.5) }
	return math.floor(value+0.5)
}

layout_unit_position :: proc(value: f32) -> Layout_Unit {
	if math.is_nan(value) || math.is_inf(value) { return 0 }
	scaled := value*LAYOUT_UNIT_SCALE
	if scaled > LAYOUT_UNIT_LIMIT { scaled = LAYOUT_UNIT_LIMIT }
	if scaled < -LAYOUT_UNIT_LIMIT { scaled = -LAYOUT_UNIT_LIMIT }
	return Layout_Unit(i64(layout_round_nearest(scaled)))
}

layout_unit_extent :: proc(value: f32) -> Layout_Unit {
	if math.is_nan(value) || math.is_inf(value) || value <= 0 { return 0 }
	scaled := value*LAYOUT_UNIT_SCALE
	if scaled > LAYOUT_UNIT_LIMIT { scaled = LAYOUT_UNIT_LIMIT }
	return Layout_Unit(i64(math.ceil(scaled)))
}

// Finite maximum constraints round inward so quantization never permits a
// measured extent to exceed the caller's bound. Minimum extents round out.
layout_unit_maximum :: proc(value: f32) -> Layout_Unit {
	if math.is_nan(value) || math.is_inf(value) || value < 0 { return 0 }
	scaled := value*LAYOUT_UNIT_SCALE
	if scaled > LAYOUT_UNIT_LIMIT { scaled = LAYOUT_UNIT_LIMIT }
	return Layout_Unit(i64(math.floor(scaled)))
}

layout_unit_to_f32 :: proc(value: Layout_Unit) -> f32 {
	return f32(i64(value))/LAYOUT_UNIT_SCALE
}

layout_target_rect_from_rect :: proc(rect: Rect) -> Target_Layout_Rect {
	left := layout_unit_position(rect.x)
	top := layout_unit_position(rect.y)
	right := layout_unit_position(rect.x+maxf(rect.w, 0))
	bottom := layout_unit_position(rect.y+maxf(rect.h, 0))
	if right < left { right = left }
	if bottom < top { bottom = top }
	return Target_Layout_Rect{left, top, right, bottom}
}

layout_target_rect_to_rect :: proc(target: Target_Layout_Rect) -> Rect {
	left, top := layout_unit_to_f32(target.left), layout_unit_to_f32(target.top)
	right, bottom := layout_unit_to_f32(target.right), layout_unit_to_f32(target.bottom)
	return Rect{left, top, maxf(right-left, 0), maxf(bottom-top, 0)}
}

layout_snap_edge :: proc(edge: Layout_Unit, scale: f32) -> f32 {
	logical := layout_unit_to_f32(edge)
	return layout_round_nearest(logical*scale)/scale
}

layout_finalize_target_rect :: proc(target: Target_Layout_Rect, scale_x, scale_y: f32) -> Rect {
	sx := scale_x if scale_x > 0 && !math.is_nan(scale_x) && !math.is_inf(scale_x) else 1
	sy := scale_y if scale_y > 0 && !math.is_nan(scale_y) && !math.is_inf(scale_y) else 1
	left := layout_snap_edge(target.left, sx)
	right := layout_snap_edge(target.right, sx)
	top := layout_snap_edge(target.top, sy)
	bottom := layout_snap_edge(target.bottom, sy)
	return Rect{left, top, maxf(right-left, 0), maxf(bottom-top, 0)}
}

layout_finalize_rect :: proc(rect: Rect, scale_x, scale_y: f32) -> Rect {
	return layout_finalize_target_rect(layout_target_rect_from_rect(rect), scale_x, scale_y)
}

layout_rect_to_target :: proc(rect: Rect) -> Rect {
	return layout_target_rect_to_rect(layout_target_rect_from_rect(rect))
}

layout_axis_constraint_normalize :: proc(minimum, maximum: f32) -> Layout_Axis_Constraint {
	min_value := minimum
	if math.is_nan(min_value) || math.is_inf(min_value) || min_value < 0 { min_value = 0 }
	min_units := layout_unit_extent(min_value)
	if maximum < 0 || math.is_nan(maximum) || math.is_inf(maximum) {
		return Layout_Axis_Constraint{min=min_units, max=min_units, unbounded_max=true}
	}
	max_units := layout_unit_maximum(maximum)
	if max_units < min_units { max_units = min_units }
	return Layout_Axis_Constraint{min=min_units, max=max_units}
}

layout_constraints_equal :: proc(a, b: Layout_Constraints) -> bool {
	return a.width == b.width && a.height == b.height
}

layout_measure_dependencies :: proc(rt: ^Runtime, node: ^Node) -> Measure_Dependencies {
	if rt == nil || node == nil { return {} }
	return Measure_Dependencies{
		metrics_generation=node.style_generations.metrics,
		typography_generation=node.style_generations.typography,
		font_generation=rt.text_engine.font_generation,
	}
}

layout_measure_dependencies_hash :: proc(dependencies: Measure_Dependencies) -> u64 {
	h := hash_mix(1469598103934665603, u64(dependencies.metrics_generation))
	h = hash_mix(h, u64(dependencies.typography_generation))
	h = hash_mix(h, dependencies.font_generation)
	return h
}

layout_size_is_fit_content :: proc(value: f32) -> bool {
	return value == LAYOUT_SIZE_FIT_CONTENT
}

// Horizontal-only flow still needs the height of its children when fitting
// the viewport. A declared logical height stays authoritative.
scroll_measures_flow_height :: proc(node: ^Node) -> bool {
	return node.kind == .Scroll_Region && (node.scroll_content_height_auto ||
		(node.scroll_content_width_auto && node.scroll_content_height == 0))
}

// layout_node_is_flow_box reports whether a node can take its size from its
// flow children. ui.scroll_content shares the Virtual_List kind with a virtual
// list's row viewport, so it counts too. A row viewport states its height and
// never asks for a fit-content width, so it keeps the size its list gave it.
layout_node_is_flow_box :: proc(node: ^Node) -> bool {
	if node == nil || (node.kind != .Container && node.kind != .Virtual_List) { return false }
	return node.style.direction == .Column || node.style.direction == .Row
}

layout_node_has_content_height :: proc(node: ^Node) -> bool {
	if node == nil || node.adaptive_owner { return false }
	if node.kind == .Scroll_Region && node.scroll_content_height_auto { return true }
	if !layout_size_is_fit_content(node.style.height) { return false }
	if node.kind == .Scroll_Region { return true }
	return layout_node_is_flow_box(node)
}

// An explicit fit-content boundary opts its descendants into natural main-axis
// measurement. Within that bounded subtree, an ordinary auto-height flow box
// derives its height from its own direct children. Outside such a subtree,
// negative dimensions keep the existing externally allocated/intrinsic policy.
// The parent chain is the description tree, so this is a bounded recursive
// dependency walk rather than a layout convergence pass.
layout_node_uses_content_height :: proc(rt: ^Runtime, node: ^Node) -> bool {
	if rt == nil || node == nil || node.adaptive_owner { return false }
	rt.stats.measure_content_scope_checks += 1
	if layout_node_has_content_height(node) { return true }
	if !layout_node_is_flow_box(node) || node.style.height >= 0 { return false }
	parent, found := rt.nodes[node.parent]
	if !found || parent == nil || node.parent == 0 { return false }
	return layout_node_uses_content_height(rt, parent)
}

// layout_node_has_content_width reports an explicit content-width boundary:
// a Row or Column flow box whose width is LAYOUT_SIZE_FIT_CONTENT.
layout_node_has_content_width :: proc(node: ^Node) -> bool {
	if node == nil || node.adaptive_owner { return false }
	if !layout_size_is_fit_content(node.style.width) { return false }
	return layout_node_is_flow_box(node)
}

// Width mirrors the height rule above. Inside an explicit content-width
// boundary, an ordinary auto-width Row or Column Container derives its natural
// width from its own direct flow children: a Column from the widest child, a
// Row from the sum of its children and gaps. The walk stops at explicit widths
// and at the tree edge, so it is a bounded dependency, not a solver.
layout_node_uses_content_width :: proc(rt: ^Runtime, node: ^Node) -> bool {
	// Applications that never declare a content-width container skip the
	// ancestor walk entirely (measured: it cost deep auto-width trees up to
	// about 10% before this gate).
	if rt == nil || !rt.content_width_declared || node == nil || node.adaptive_owner { return false }
	if layout_node_has_content_width(node) { return true }
	// Only a Container inherits. A virtual list's row viewport leaves its width
	// unspecified and must not take it from whichever rows are realized.
	if node.kind != .Container || node.style.width >= 0 ||
		(node.style.direction != .Column && node.style.direction != .Row) { return false }
	parent, found := rt.nodes[node.parent]
	if !found || parent == nil || node.parent == 0 { return false }
	return parent.scroll_content_width_auto || layout_node_uses_content_width(rt, parent)
}

// layout_measure_content_width returns a content-width container's natural
// outer width. Each flow child is measured with its authored constraints, so
// text reports its one-line (natural) width and nested content-width
// containers recurse.
// Positioned children never contribute flow size.
layout_measure_content_width :: proc(rt: ^Runtime, node: ^Node) -> Layout_Unit {
	if rt == nil || node == nil { return 0 }
	total: i64 = 0
	widest: Layout_Unit = 0
	realized_children := 0
	for child_id in node.children {
		child, ok := rt.nodes[child_id]
		if !ok || child == nil || !child.active { continue }
		if positioned_placement_is_valid(child.placement) { continue }
		realized_children += 1
		// Natural width is the one-line width. Force an unbounded shape so a run
		// a Row last wrapped at a narrower assigned width cannot stand in for it.
		measured := layout_measure_node(rt, child, layout_authored_child_constraints(rt, child), force_unbounded_text_shape=true)
		if node.style.direction == .Row {
			total = layout_content_add_units(total, measured.size.width)
		} else if measured.size.width > widest {
			widest = measured.size.width
		}
	}
	if node.style.direction == .Column {
		total = i64(widest)
	} else if realized_children > 1 {
		gap := layout_unit_extent(maxf(node.style.gap, 0))
		for _ in 1..<realized_children { total = layout_content_add_units(total, gap) }
	}
	padding := layout_unit_extent(maxf(node.style.padding, 0))
	total = layout_content_add_units(total, padding)
	total = layout_content_add_units(total, padding)
	return Layout_Unit(total)
}

// layout_control_default_height combines independent theme preference,
// minimum target size, and measured text/padding. An explicit authored height
// bypasses this preference in layout_measure_intrinsic_size as before.
layout_control_default_height :: proc(rt: ^Runtime, node: ^Node) -> f32 {
	if node == nil { return 0 }
	kind := Control_Metric_Kind.Button
	#partial switch node.kind {
	case .Button: kind = .Button
	case .Checkbox: kind = .Checkbox
	case .Slider: kind = .Slider
	case .Text_Field: kind = .Text_Field
	case: return 0
	}
	metric := style_control_metric(rt, node.style_environment, kind)
	padding_y := metric.content_padding_y
	// Button_Content_Style is an existing explicit authoring override. The
	// default value follows theme density/metrics; custom values retain their
	// original logical-unit meaning.
	if node.kind == .Button && node.button_content_style != DEFAULT_BUTTON_CONTENT_STYLE {
		padding_y = maxf(node.button_content_style.padding_y, 0)
	}
	text_height: f32 = 0
	if node.text_run_valid { text_height = node.text_run.height }
	return maxf(maxf(metric.preferred_height, metric.minimum_hit_height), text_height+2*padding_y)
}

// layout_node_min_height includes a control's theme target minimum only while
// its height is implicit. An authored height opts out; an authored max-height
// can also cap the target unless the application supplied a contradictory
// explicit min-height, which is left for the normal constraint diagnostic.
layout_node_min_height :: proc(rt: ^Runtime, node: ^Node) -> f32 {
	if node == nil { return 0 }
	minimum := maxf(node.style.min_height, 0)
	if node.style.height >= 0 { return minimum }
	kind := Control_Metric_Kind.Button
	#partial switch node.kind {
	case .Button: kind = .Button
	case .Checkbox: kind = .Checkbox
	case .Slider: kind = .Slider
	case .Text_Field: kind = .Text_Field
	case: return minimum
	}
	target := style_control_metric(rt, node.style_environment, kind).minimum_hit_height
	minimum = maxf(minimum, target)
	if node.style.max_height >= 0 && node.style.min_height <= node.style.max_height {
		minimum = minf(minimum, node.style.max_height)
	}
	return minimum
}

// Content signatures cover only realized descendants whose sizes contribute
// to this measured container. Virtual lists contribute their declared extent
// through the Scroll_Region node and never walk unrealized items. The caller
// supplies the active boundary as the walk descends, avoiding an ancestor
// search for every node in each recursive signature.
layout_measure_content_signature_walk :: proc(rt: ^Runtime, node: ^Node, content_height_active: bool, content_width_active := false) -> u64 {
	if rt == nil || node == nil || (!content_height_active && !content_width_active) { return 0 }
	rt.stats.measure_signature_nodes_visited += 1
	h := hash_mix(1469598103934665603, node.layout_hash)
	h = hash_mix(h, u64(node.kind))
	h = hash_mix(h, u64(transmute(u32)node.scroll_content_height))
	h = hash_mix(h, u64(node.scroll_content_height_auto ? 1 : 0) | u64(node.scroll_content_width_auto ? 2 : 0))
	// Scroll regions measure their declared logical extent, not the currently
	// realized virtual rows. Scrolling therefore does not perturb this key.
	if node.kind == .Scroll_Region && !scroll_measures_flow_height(node) { return h }
	for child_id in node.children {
		rt.stats.measure_signature_children_examined += 1
		child, ok := rt.nodes[child_id]
		if !ok || child == nil || !child.active { continue }
		if positioned_placement_is_valid(child.placement) { continue }
		state := rt.measure_states[child_id]
		h = hash_mix(h, u64(child_id))
		h = hash_mix(h, child.layout_hash)
		h = hash_mix(h, state.input_revision)
		h = hash_mix(h, u64(transmute(u32)child.scroll_content_height))
		h = hash_mix(h, u64(state.cache_key.valid ? 1 : 0))
		if state.cache_key.valid {
			h = hash_mix(h, u64(i64(state.result.size.width)))
			h = hash_mix(h, u64(i64(state.result.size.height)))
			h = hash_mix(h, u64(i64(state.cache_key.constraints.width.min)))
			h = hash_mix(h, u64(i64(state.cache_key.constraints.width.max)))
			h = hash_mix(h, u64(state.cache_key.constraints.width.unbounded_max ? 1 : 0))
			h = hash_mix(h, u64(i64(state.cache_key.constraints.height.min)))
			// A clamp-insensitive child's result is identical for every bounded
			// maximum at or above its floor (layout_measure_height_max_reusable).
			// Hash the floor instead of the most recent requester's maximum so a
			// content parent and the layout pass do not invalidate each other.
			if state.height_max_floor_valid && !state.cache_key.constraints.height.unbounded_max {
				h = hash_mix(h, 0xF100)
				h = hash_mix(h, u64(i64(state.height_max_floor)))
			} else {
				h = hash_mix(h, u64(i64(state.cache_key.constraints.height.max)))
			}
			h = hash_mix(h, u64(state.cache_key.constraints.height.unbounded_max ? 1 : 0))
			h = hash_mix(h, layout_measure_dependencies_hash(state.cache_key.dependencies))
			for dependency in Axis_Dependency {
				h = hash_mix(h, u64(dependency in state.result.input_axis_dependencies ? 1 : 0))
			}
		}
		child_uses_content_height := false
		child_uses_content_width := false
		if !child.adaptive_owner {
			flow_box := layout_node_is_flow_box(child)
			if layout_node_has_content_height(child) {
				child_uses_content_height = true
			} else if content_height_active && flow_box && child.style.height < 0 {
				child_uses_content_height = true
			}
			if layout_node_has_content_width(child) {
				child_uses_content_width = true
			} else if content_width_active && flow_box && child.kind == .Container && child.style.width < 0 {
				child_uses_content_width = true
			}
		}
		if child_uses_content_height || child_uses_content_width {
			h = hash_mix(h, layout_measure_content_signature_walk(rt, child, child_uses_content_height, child_uses_content_width))
		}
	}
	return h
}

layout_measure_content_signature :: proc(rt: ^Runtime, node: ^Node) -> u64 {
	if rt == nil || node == nil { return 0 }
	height_active := layout_node_uses_content_height(rt, node)
	width_active := layout_node_uses_content_width(rt, node)
	if !height_active && !width_active { return 0 }
	return layout_measure_content_signature_walk(rt, node, height_active, width_active)
}
layout_content_child_constraints :: proc(
	rt: ^Runtime,
	parent: ^Node,
	child: ^Node,
	parent_constraints: Layout_Constraints,
	assigned_width: f32 = -1,
) -> Layout_Constraints {
	if parent == nil || child == nil { return {} }
	content_width: f32 = parent.bounds.w-2*maxf(parent.style.padding, 0)
	if !parent_constraints.width.unbounded_max {
		content_width = layout_unit_to_f32(parent_constraints.width.max)-2*maxf(parent.style.padding, 0)
	}
	if assigned_width >= 0 { content_width = assigned_width
	} else if child.style.width >= 0 { content_width = child.style.width }
	content_width = clampf(content_width, child.style.min_width, child.style.max_width)
	width := layout_axis_constraint_normalize(content_width, content_width)
	// A content-width child takes its natural width up to the available width.
	// So does text a Column aligns, as layout_text_measure_constraints asks.
	if assigned_width < 0 && child.style.width < 0 &&
		(layout_node_uses_content_width(rt, child) || layout_column_text_uses_natural_width(parent, child)) {
		width = layout_axis_constraint_normalize(maxf(child.style.min_width, 0), content_width)
	}

	min_height := layout_node_min_height(rt, child)
	height := layout_axis_constraint_normalize(min_height, child.style.max_height)
	if child.style.height >= 0 {
		assigned_height := clampf(child.style.height, min_height, child.style.max_height)
		height = layout_axis_constraint_normalize(assigned_height, assigned_height)
	} else if layout_node_uses_content_height(rt, child) && !parent_constraints.height.unbounded_max {
		max_height := layout_unit_to_f32(parent_constraints.height.max)
		if child.style.max_height >= 0 { max_height = minf(max_height, child.style.max_height) }
		height = layout_axis_constraint_normalize(min_height, max_height)
	}
	return Layout_Constraints{width=width, height=height}
}

// Measure a child before its parent assigns a flow size, while preserving the
// child's authored dimensions and min/max constraints. Unspecified axes stay
// open for intrinsic measurement. A Row later remeasures at its assigned
// width; positioned children use these constraints for their retained extent.
layout_authored_child_constraints :: proc(rt: ^Runtime, child: ^Node) -> Layout_Constraints {
	if child == nil { return {} }
	width := layout_axis_constraint_normalize(child.style.min_width, child.style.max_width)
	if child.style.width >= 0 {
		assigned_width := clampf(child.style.width, child.style.min_width, child.style.max_width)
		width = layout_axis_constraint_normalize(assigned_width, assigned_width)
	}
	min_height := layout_node_min_height(rt, child)
	height := layout_axis_constraint_normalize(min_height, child.style.max_height)
	if child.style.height >= 0 {
		assigned_height := clampf(child.style.height, min_height, child.style.max_height)
		height = layout_axis_constraint_normalize(assigned_height, assigned_height)
	}
	return Layout_Constraints{width=width, height=height}
}

layout_content_row_assigned_child_constraints :: proc(
	rt: ^Runtime,
	child: ^Node,
	assigned_width: f32,
	parent_constraints: Layout_Constraints,
) -> Layout_Constraints {
	if child == nil { return {} }
	width := clampf(assigned_width, child.style.min_width, child.style.max_width)
	min_height := layout_node_min_height(rt, child)
	height := layout_axis_constraint_normalize(min_height, child.style.max_height)
	if child.style.height >= 0 {
		assigned_height := clampf(child.style.height, min_height, child.style.max_height)
		height = layout_axis_constraint_normalize(assigned_height, assigned_height)
	} else if layout_node_uses_content_height(rt, child) && !parent_constraints.height.unbounded_max {
		max_height := layout_unit_to_f32(parent_constraints.height.max)
		if child.style.max_height >= 0 { max_height = minf(max_height, child.style.max_height) }
		height = layout_axis_constraint_normalize(min_height, max_height)
	}
	return Layout_Constraints{
		width=layout_axis_constraint_normalize(width, width),
		height=height,
	}
}

layout_content_add_units :: proc(total: i64, amount: Layout_Unit) -> i64 {
	limit := i64(1 << 50)
	value := i64(amount)
	if value <= 0 { return total }
	if total >= limit-value { return limit }
	return total+value
}

layout_measure_content_height :: proc(rt: ^Runtime, node: ^Node, constraints: Layout_Constraints) -> Layout_Unit {
	if rt == nil || node == nil { return 0 }
	content_constraints := constraints
	if node.kind == .Scroll_Region && !scroll_measures_flow_height(node) {
		outer := layout_unit_extent(node.scroll_content_height+2*maxf(node.style.padding, 0))
		style_constraint := layout_axis_constraint_normalize(node.style.min_height, node.style.max_height)
		return layout_measure_constrain_axis(outer, style_constraint)
	}
	if scroll_measures_flow_height(node) {
		content_constraints.height = layout_axis_constraint_normalize(0, -1)
	}
	if (node.kind != .Container && node.kind != .Virtual_List && node.kind != .Scroll_Region) ||
		(node.style.direction != .Column && node.style.direction != .Row) {
		record_trace(rt, .Measure, node.id, "fit-content height currently requires a Row or Column Container")
		return 0
	}
	total: i64 = 0
	realized_children := 0
	if node.style.direction == .Column {
		for child_id in node.children {
			child, ok := rt.nodes[child_id]
			if !ok || child == nil || !child.active { continue }
			// Positioned children own explicit placement, not flow space.
			if positioned_placement_is_valid(child.placement) { continue }
			realized_children += 1
			child_constraints := layout_content_child_constraints(rt, node, child, content_constraints)
			measured := layout_measure_node(rt, child, child_constraints)
			child_state := rt.measure_states[child_id]
			child_state.parent_size_dependencies = {.Height_To_Height}
			rt.measure_states[child_id] = child_state
			total = layout_content_add_units(total, measured.size.height)
		}
		if realized_children > 1 {
			gap := layout_unit_extent(maxf(node.style.gap, 0))
			for _ in 1..<realized_children { total = layout_content_add_units(total, gap) }
		}
	} else {
		children := make([dynamic]Node_ID, 0, len(node.children), allocator=rt.scratch_allocator)
		defer delete(children)
		for child_id in node.children {
			child, ok := rt.nodes[child_id]
			if !ok || child == nil || !child.active { continue }
			if positioned_placement_is_valid(child.placement) { continue }
			append(&children, child_id)
			// Resolve an intrinsic main-axis ideal first. This pass deliberately
			// leaves non-explicit widths unbounded so a wrapped label does not
			// mistake the full Row proposal for its natural width. A grow child
			// without compression has an allocator ideal equal to its minimum, so
			// measuring its full subtree here cannot affect the allocation. Defer
			// that child to the assigned-width pass below; otherwise alternating
			// nested content Rows repeatedly measure the same subtree at every
			// ancestor before and after width allocation.
			row_width_is_definite := !content_constraints.width.unbounded_max || node.style.width >= 0
			uncompressed_grow := layout_child_effective_grow(rt, child, .Row) > 0 && layout_child_effective_compress_weight(rt, child, .Row) <= 0
			if !node.scroll_content_width_auto && row_width_is_definite && uncompressed_grow { continue }
			_ = layout_measure_node(rt, child, layout_authored_child_constraints(rt, child), force_unbounded_text_shape=layout_child_effective_compress_weight(rt, child, .Row) > 0)
		}
		realized_children = len(children)
		max_child_height: Layout_Unit = 0
		row_width: f32 = -1
		if !content_constraints.width.unbounded_max {
			row_width = layout_unit_to_f32(content_constraints.width.max)
		} else if node.style.width >= 0 {
			row_width = clampf(node.style.width, node.style.min_width, node.style.max_width)
		}
		if row_width >= 0 && realized_children > 0 {
			padding_units := layout_unit_extent(maxf(node.style.padding, 0))
			outer_units := layout_unit_maximum(row_width)
			inner_units := i64(outer_units)-2*i64(padding_units)
			if inner_units < 0 { inner_units = 0 }
			gap_units := layout_unit_extent(maxf(node.style.gap, 0))
			gap_total := u128(i64(gap_units))*u128(realized_children-1)
			available_units: Layout_Unit = 0
			if gap_total < u128(inner_units) { available_units = Layout_Unit(inner_units-i64(gap_total)) }
			main_sizes := make([]f32, realized_children, allocator=rt.scratch_allocator)
			defer delete(main_sizes, rt.scratch_allocator)
			resolve_main_sizes(rt, children[:], .Row, available_units, main_sizes, preserve_ideal=node.scroll_content_width_auto)
			for child_id, index in children {
				child := rt.nodes[child_id]
				child_constraints := layout_content_row_assigned_child_constraints(rt, child, main_sizes[index], content_constraints)
				measured := layout_measure_node(rt, child, child_constraints)
				child_state := rt.measure_states[child_id]
				child_state.parent_size_dependencies = {.Width_To_Height, .Height_To_Height}
				rt.measure_states[child_id] = child_state
				if measured.size.height > max_child_height { max_child_height = measured.size.height }
			}
		} else {
			// No finite width was assigned. Keep width-dependent text at its
			// intrinsic one-line measure until a parent supplies real width.
			for child_id in children {
				child_state := rt.measure_states[child_id]
				child_state.parent_size_dependencies = {.Width_To_Height, .Height_To_Height}
				rt.measure_states[child_id] = child_state
				if child_state.result.size.height > max_child_height { max_child_height = child_state.result.size.height }
			}
		}
		total = layout_content_add_units(total, max_child_height)
	}
	padding := layout_unit_extent(maxf(node.style.padding, 0))
	total = layout_content_add_units(total, padding)
	total = layout_content_add_units(total, padding)
	// A fit-content container with no realized children measures its padding.
	// This is a valid container state, and it is also the observable result
	// when a scoped helper's children were described outside the invocation
	// block (the reported "dark strip"). Report the state without assigning
	// intent.
	if realized_children == 0 {
		record_trace(rt, .Measure, node.id, trace_format(rt,
			"fit-content container has no realized children: measured height is padding only (%.3f) for %s",
			layout_unit_to_f32(Layout_Unit(total)),
			node.label,
		))
	}
	return Layout_Unit(total)
}

layout_measure_content_dependencies :: proc(
	rt: ^Runtime,
	node: ^Node,
	constraints: Layout_Constraints,
) -> Measure_Constraint_Dependencies {
	if rt == nil || node == nil ||
		(node.kind != .Container && node.kind != .Virtual_List && !scroll_measures_flow_height(node)) { return {} }
	dependencies: Measure_Constraint_Dependencies
	if node.scroll_content_width_auto { dependencies += {.Width_To_Height} }
	if !constraints.width.unbounded_max { dependencies += {.Width_To_Width} }
	if !constraints.height.unbounded_max &&
		!scroll_measures_flow_height(node) {
		dependencies += {.Height_To_Height}
	}
	for child_id in node.children {
		child, ok := rt.nodes[child_id]
		if !ok || child == nil || !child.active { continue }
		if positioned_placement_is_valid(child.placement) { continue }
		child_state := rt.measure_states[child_id]
		if .Width_To_Height in child_state.result.input_axis_dependencies {
			dependencies += {.Width_To_Height}
		}
	}
	return dependencies
}

layout_measure_key_matches :: proc(state: Measure_State, key: Measure_Cache_Key) -> bool {
	if !state.cache_key.valid { return false }
	old := state.cache_key
	if old.input_revision != key.input_revision || old.content_signature != key.content_signature || old.dependencies != key.dependencies {
		return false
	}
	if layout_constraints_equal(old.constraints, key.constraints) { return true }
	return layout_measure_height_max_reusable(state, key.constraints)
}

// Measurement uses a bounded height maximum only to clamp: intrinsic and
// content measurement never read its value otherwise, and text shaping depends
// on width alone. A result whose retained floor fits under the requested
// maximum is therefore exactly the result a fresh measurement would produce.
// Width, height minimum and boundedness must still match exactly. Without
// this, a node measured once by its content parent (against the parent's
// outer maximum) and again by layout (against the parent's inner space)
// misses on every pass and remeasures its whole subtree at every ancestor.
layout_measure_height_max_reusable :: proc(state: Measure_State, constraints: Layout_Constraints) -> bool {
	old := state.cache_key.constraints
	if !state.height_max_floor_valid || old.width != constraints.width { return false }
	if old.height.min != constraints.height.min { return false }
	if old.height.unbounded_max || constraints.height.unbounded_max { return false }
	return state.height_max_floor <= constraints.height.max
}

// The floor is the natural (pre-clamp) height when it fits under the bounded
// maximum, combined with every realized flow child's floor. Children measured
// against constraints independent of this maximum only make the floor more
// conservative. Any clamp by the maximum makes the result exact-match only.
layout_measure_height_max_floor :: proc(
	rt: ^Runtime,
	node: ^Node,
	constraints: Layout_Constraints,
	natural_height: Layout_Unit,
	content_height: bool,
) -> (floor: Layout_Unit, valid: bool) {
	if !constraints.height.unbounded_max && natural_height > constraints.height.max { return 0, false }
	floor = natural_height
	if !content_height { return floor, true }
	for child_id in node.children {
		child, ok := rt.nodes[child_id]
		if !ok || child == nil || !child.active { continue }
		if positioned_placement_is_valid(child.placement) { continue }
		child_state, state_ok := rt.measure_states[child_id]
		if !state_ok || !child_state.cache_key.valid || !child_state.height_max_floor_valid { return 0, false }
		if child_state.height_max_floor > floor { floor = child_state.height_max_floor }
	}
	return floor, true
}

layout_measure_changed_axes :: proc(old, next: Measure_Result) -> Layout_Axes {
	changed: Layout_Axes = {}
	if old.size.width != next.size.width { changed += {.Width} }
	if old.size.height != next.size.height { changed += {.Height} }
	return changed
}

layout_axes_intersection :: proc(a, b: Layout_Axes) -> Layout_Axes {
	result: Layout_Axes = {}
	for axis in Layout_Axis {
		if axis in a && axis in b { result += {axis} }
	}
	return result
}

layout_axes_difference :: proc(a, b: Layout_Axes) -> Layout_Axes {
	result: Layout_Axes = {}
	for axis in Layout_Axis {
		if axis in a && !(axis in b) { result += {axis} }
	}
	return result
}

// A layout boundary may contain invalidation only on axes whose outer size is
// independent of its descendants. Ordinary -1 sizes are parent allocated;
// FIT_CONTENT explicitly makes that outer axis depend on child measurement.
layout_boundary_stable_axes :: proc(node: ^Node) -> Layout_Axes {
	if node == nil { return {} }
	stable: Layout_Axes = {}
	if .Width in node.layout_boundary_axes && !layout_size_is_fit_content(node.style.width) { stable += {.Width} }
	if .Height in node.layout_boundary_axes && !layout_size_is_fit_content(node.style.height) { stable += {.Height} }
	return stable
}

layout_measure_result_equal :: proc(a, b: Measure_Result) -> bool {
	return a.size == b.size && a.baseline == b.baseline && a.baseline_valid == b.baseline_valid &&
	       a.input_axis_dependencies == b.input_axis_dependencies
}

layout_parent_placement_depends_on :: proc(state: Measure_State, changed: Layout_Axes) -> bool {
	for axis in Layout_Axis {
		if axis in changed && axis in state.parent_layout_dependencies { return true }
	}
	return false
}

layout_map_child_size_change :: proc(dependencies: Parent_Size_Dependencies, child_axes: Layout_Axes) -> Layout_Axes {
	changed: Layout_Axes = {}
	if .Width in child_axes {
		if .Width_To_Width in dependencies { changed += {.Width} }
		if .Width_To_Height in dependencies { changed += {.Height} }
	}
	if .Height in child_axes {
		if .Height_To_Width in dependencies { changed += {.Width} }
		if .Height_To_Height in dependencies { changed += {.Height} }
	}
	return changed
}

measure_constraint_change_reason :: proc(axis: string, old, next: Layout_Axis_Constraint, allocator: mem.Allocator) -> string {
	return fmt.aprintf("normalized %s constraint min=%.3f max=%.3f unbounded=%t → min=%.3f max=%.3f unbounded=%t",
		axis, layout_unit_to_f32(old.min), layout_unit_to_f32(old.max), old.unbounded_max,
		layout_unit_to_f32(next.min), layout_unit_to_f32(next.max), next.unbounded_max, allocator=allocator)
}

measure_cache_reason :: proc(old, next: Measure_Cache_Key, allocator: mem.Allocator) -> string {
	if !old.valid { return "no retained constraints; initial measure" }
	if old.input_revision != next.input_revision { return "local measurement-input fingerprint changed" }
	if old.content_signature != next.content_signature { return "realized content measurement signature changed" }
	metrics_changed := old.dependencies.metrics_generation != next.dependencies.metrics_generation
	typography_changed := old.dependencies.typography_generation != next.dependencies.typography_generation
	font_changed := old.dependencies.font_generation != next.dependencies.font_generation
	if metrics_changed && typography_changed && font_changed {
		return "metrics, typography, and font dependency generations changed"
	}
	if metrics_changed && typography_changed { return "metrics and typography dependency generations changed" }
	if metrics_changed && font_changed { return "metrics and font dependency generations changed" }
	if typography_changed && font_changed { return "typography and font dependency generations changed" }
	if metrics_changed { return "metrics dependency generation changed" }
	if typography_changed { return "typography dependency generation changed" }
	if font_changed { return "font dependency generation changed" }
	if !layout_constraints_equal(old.constraints, next.constraints) {
		width_changed := old.constraints.width != next.constraints.width
		height_changed := old.constraints.height != next.constraints.height
		if width_changed && height_changed {
			width_reason := measure_constraint_change_reason("width", old.constraints.width, next.constraints.width, allocator)
			height_reason := measure_constraint_change_reason("height", old.constraints.height, next.constraints.height, allocator)
			combined := fmt.aprintf("%s; %s", width_reason, height_reason, allocator=allocator)
			delete(width_reason, allocator)
			delete(height_reason, allocator)
			return combined
		}
		if width_changed { return measure_constraint_change_reason("width", old.constraints.width, next.constraints.width, allocator) }
		return measure_constraint_change_reason("height", old.constraints.height, next.constraints.height, allocator)
	}
	return "declared measurement dependency changed"
}

layout_measure_intrinsic_size :: proc(rt: ^Runtime, node: ^Node) -> Layout_Size {
	padding_x: f32 = 0
	padding_y: f32 = 0
	if node.kind == .Button {
		padding_x = maxf(node.button_content_style.padding_x, 0)
		padding_y = maxf(node.button_content_style.padding_y, 0)
	}
	width := node.style.width
	height := node.style.height
	if node.kind == .Image {
		if image, ok := image_resolve(rt, Image_Handle(node.paint_value)); ok && image.width > 0 && image.height > 0 {
			if width < 0 && height >= 0 { width = height*f32(image.width)/f32(image.height) }
			if height < 0 && width >= 0 { height = width*f32(image.height)/f32(image.width) }
			if width < 0 { width = f32(image.width) }
			if height < 0 { height = f32(image.height) }
		}
	}
	if width < 0 {
		#partial switch node.kind {
		case .Checkbox:
			width = 116
			if node.text_run_valid { width = node.text_run.width+36 }
		case .Slider: width = 180
		case .Text_Field:
			inset_x := style_text_field_horizontal_inset(rt, node.style_environment)
			width = 80+2*inset_x
			if node.text_run_valid { width = node.text_run.width+2*inset_x }
		case:
			width = 80+2*padding_x
			if node.text_run_valid { width = node.text_run.width+2*padding_x }
		}
		if node.kind == .Button && node.icon_id != .None { width += ICON_TRAILING_SLOT_WIDTH }
	}
	if height < 0 {
		if node.kind == .Button || node.kind == .Checkbox || node.kind == .Slider || node.kind == .Text_Field {
			height = layout_control_default_height(rt, node)
		} else {
			height = 24+2*padding_y
			if node.text_run_valid { height = node.text_run.height+2*padding_y }
		}
	}
	width = clampf(width, node.style.min_width, node.style.max_width)
	height = clampf(height, layout_node_min_height(rt, node), node.style.max_height)
	return Layout_Size{layout_unit_extent(width), layout_unit_extent(height)}
}

layout_measure_constrain_axis :: proc(value: Layout_Unit, constraint: Layout_Axis_Constraint) -> Layout_Unit {
	result := value
	if result < constraint.min { result = constraint.min }
	if !constraint.unbounded_max && result > constraint.max { result = constraint.max }
	return result
}

layout_measure_node :: proc(
	rt: ^Runtime,
	node: ^Node,
	constraints: Layout_Constraints,
	force_unbounded_text_shape := false,
) -> Measure_Result {
	if rt == nil || node == nil { return {} }
	state := rt.measure_states[node.id]
	state.parent_layout_dependencies = layout_parent_placement_axes(rt, node)
	rt.stats.measure_requests += 1
	rt.stats.stage_visits[.Measure] += 1
	key := Measure_Cache_Key{
		constraints=constraints,
		input_revision=state.input_revision,
		content_signature=layout_measure_content_signature(rt, node),
		dependencies=layout_measure_dependencies(rt, node),
		valid=true,
	}
	// A wrapped retained run cannot satisfy a forced natural-width request,
	// even if the ordinary measurement cache key matches.
	natural_request_needs_shape := force_unbounded_text_shape && constraints.width.unbounded_max &&
		node_has_text_product(node.kind, node.button_presentation) &&
		node.text_run_valid && node.text_run.max_width > 0
	trace_lookup_key := key
	trace_previous_key := Measure_Cache_Key{}
	when MEASURE_REQUEST_TRACE_ENABLED {
		trace_previous_key = state.cache_key
	}
	key_matches := layout_measure_key_matches(state, key)
	if !natural_request_needs_shape && key_matches {
		// Retain the latest request's constraints so retained remeasurement
		// (dirty queue, parent propagation) replays what layout last asked for.
		// The floor still fits under them, so the result stays valid.
		state.cache_key.constraints = key.constraints
		rt.measure_states[node.id] = state
		rt.stats.measure_cache_hits += 1
		when MEASURE_REQUEST_TRACE_ENABLED {
			measure_request_trace_record(rt, node, trace_lookup_key, state.cache_key, true, force_unbounded_text_shape,
				.None, state.height_max_floor, state.height_max_floor_valid)
		}
		dirty_set(&node.dirty, .Measure, false)
		return state.result
	}
	rt.measure_states[node.id] = state
	rt.stats.measure_cache_misses += 1
	rt.stats.measure_nodes_executed += 1
	reason := "natural-width text shape" if natural_request_needs_shape && key_matches else measure_cache_reason(state.cache_key, key, rt.scratch_allocator)
	record_trace(rt, .Measure, node.id, trace_format(rt, "measure cache miss: %s", reason))
	if node_has_text_product(node.kind, node.button_presentation) {
		max_width: f32 = -1
		if !constraints.width.unbounded_max {
			max_width = layout_unit_to_f32(constraints.width.max)
		} else if node.style.width >= 0 {
			max_width = clampf(node.style.width, node.style.min_width, node.style.max_width)
		} else if node.style.max_width >= 0 {
			max_width = node.style.max_width
		}
		if max_width >= 0 {
			if node.kind == .Button {
				max_width = maxf(max_width-2*maxf(node.button_content_style.padding_x, 0), 0)
				if node.icon_id != .None { max_width = maxf(max_width-ICON_TRAILING_SLOT_WIDTH, 0) }
			}
			if node.kind == .Checkbox { max_width = maxf(max_width-36, 0) }
			if node.kind == .Text_Field { max_width = maxf(max_width-2*style_text_field_horizontal_inset(rt, node.style_environment), 0) }
		}
		shape_calls_before := rt.text_engine.shape_calls
		text_mark := perf_mark_begin()
		if prepare_text_run_node(rt, node, max_width, force_unbounded=force_unbounded_text_shape && constraints.width.unbounded_max) {
			dirty_set(&node.dirty, .Paint, true)
			dirty_set(&node.dirty, .Composite, true)
			queue_paint(rt, node.id)
		}
		perf_add_mark(rt, .Measure_Text, text_mark)
		rt.stats.text_shape_requests += rt.text_engine.shape_calls-shape_calls_before
	}
	result := Measure_Result{size=layout_measure_intrinsic_size(rt, node)}
	// A content-width container resolves its width first; its content height
	// is then measured at that width, capped by the parent's maximum.
	uses_content_width := layout_node_uses_content_width(rt, node)
	content_width: Layout_Unit = 0
	height_constraints := constraints
	if uses_content_width {
		content_width = layout_measure_content_width(rt, node)
		style_width := layout_axis_constraint_normalize(node.style.min_width, node.style.max_width)
		result.size.width = layout_measure_constrain_axis(content_width, style_width)
		resolved := layout_measure_constrain_axis(result.size.width, constraints.width)
		height_constraints.width = Layout_Axis_Constraint{min=resolved, max=resolved}
		if !constraints.width.unbounded_max { result.input_axis_dependencies += {.Width_To_Width} }
	}
	content_height: Layout_Unit = 0
	uses_content_height := layout_node_uses_content_height(rt, node)
	if uses_content_height {
		// Fit-height scroll owners need space for the horizontal bar in
		// addition to their children. Keep the bar out of the content extent.
		reserve_bar := false
		if node.scroll_content_width_auto {
			natural := layout_measure_content_width(rt, node)
			if height_constraints.width.unbounded_max || natural > height_constraints.width.max {
				reserve_bar = !height_constraints.width.unbounded_max && node.scrollbar_policy == .Auto
				height_constraints.width = {min=natural, max=natural}
			}
			reserve_bar = reserve_bar || node.scrollbar_policy == .Always
		}
		content_height = layout_measure_content_height(rt, node, height_constraints)
		if reserve_bar {
			content_height = Layout_Unit(layout_content_add_units(i64(content_height), layout_unit_extent(SCROLLBAR_THICKNESS)))
		}
		style_constraint := layout_axis_constraint_normalize(node.style.min_height, node.style.max_height)
		result.size.height = layout_measure_constrain_axis(content_height, style_constraint)
		result.input_axis_dependencies += layout_measure_content_dependencies(rt, node, constraints)
	}
	// Children measured against this node's height maximum contribute their
	// floors. A declared-extent Scroll_Region does not measure its children.
	measures_flow_children := uses_content_height && !(node.kind == .Scroll_Region && !scroll_measures_flow_height(node))
	state.height_max_floor, state.height_max_floor_valid = layout_measure_height_max_floor(
		rt, node, constraints, result.size.height, measures_flow_children)
	// The parent's normalized constraints are part of the measure contract.
	// In particular, a stretched cross axis is an exact measured output even
	// when the content's natural extent is smaller.
	result.size.width = layout_measure_constrain_axis(result.size.width, constraints.width)
	result.size.height = layout_measure_constrain_axis(result.size.height, constraints.height)
	if uses_content_width {
		// Each flow child's width now feeds this container's width. Content
		// height assigns the height dependencies above; add width afterwards.
		for child_id in node.children {
			child, ok := rt.nodes[child_id]
			if !ok || child == nil || !child.active || positioned_placement_is_valid(child.placement) { continue }
			child_state := rt.measure_states[child_id]
			child_state.parent_size_dependencies += {.Width_To_Width}
			rt.measure_states[child_id] = child_state
		}
		record_trace(rt, .Measure, node.id, trace_format(rt, "fit-content width (%s): content %.3f, measured %.3f",
			"Row children" if node.style.direction == .Row else "widest Column child",
			layout_unit_to_f32(content_width), layout_unit_to_f32(result.size.width)))
	}
	if uses_content_height {
		kind := "Column children"
		if node.kind == .Scroll_Region { kind = "scroll extent" }
		else if node.style.direction == .Row { kind = "Row children; cross-axis maximum" }
		record_trace(rt, .Measure, node.id, trace_format(rt,
			"fit-content height (%s): content %.3f, measured %.3f",
			kind,
			layout_unit_to_f32(content_height),
			layout_unit_to_f32(result.size.height),
		))
	}
	if node.text_run_valid && len(node.text_run.lines) > 0 {
		baseline := node.text_run.lines[0].baseline
		#partial switch node.kind {
		case .Text_Field:
			baseline += (layout_unit_to_f32(result.size.height)-node.text_run.height)*0.5
		case .Button:
			padding_y := maxf(node.button_content_style.padding_y, 0)
			content_height := maxf(layout_unit_to_f32(result.size.height)-2*padding_y, 0)
			if node.button_content_style.vertical == .Center { baseline += padding_y+(content_height-node.text_run.height)*0.5 }
			else if node.button_content_style.vertical == .End { baseline += padding_y+content_height-node.text_run.height }
			else { baseline += padding_y }
		case .Checkbox:
			baseline += (layout_unit_to_f32(result.size.height)-node.text_run.height)*0.5
		case .Slider:
			baseline += 1
		}
		result.baseline = layout_unit_position(baseline)
		result.baseline_valid = true
		if !constraints.width.unbounded_max {
			result.input_axis_dependencies += {.Width_To_Width}
			if node.kind == .Text_Field || node.text_style.overflow == .Wrap {
				result.input_axis_dependencies += {.Width_To_Height}
			}
		}
		if !constraints.height.unbounded_max { result.input_axis_dependencies += {.Height_To_Height} }
	}
	// Content children may have been measured while producing this result.
	// Retain their settled signature so the next identical request is a hit.
	key.content_signature = layout_measure_content_signature(rt, node)
	state.cache_key = key
	state.result = result
	rt.measure_states[node.id] = state
	when MEASURE_REQUEST_TRACE_ENABLED {
		measure_request_trace_record(rt, node, trace_lookup_key, state.cache_key, false, force_unbounded_text_shape,
			(.Natural_Width_Shape if natural_request_needs_shape && key_matches else measure_request_trace_miss_reason(trace_previous_key, trace_lookup_key)),
			state.height_max_floor, state.height_max_floor_valid)
	}
	dirty_set(&node.dirty, .Measure, false)
	return result
}

layout_measure_propagate_parent_size_change :: proc(rt: ^Runtime, child_id: Node_ID, child_axes: Layout_Axes) {
	if rt == nil || child_id == 0 || child_axes == {} { return }
	child, child_ok := rt.nodes[child_id]
	child_state, state_ok := rt.measure_states[child_id]
	if !child_ok || child == nil || !state_ok { return }
	parent_axes := layout_map_child_size_change(child_state.parent_size_dependencies, child_axes)
	if parent_axes == {} { return }
	parent, parent_ok := rt.nodes[child.parent]
	if !parent_ok || parent == nil { return }
	if !layout_node_uses_content_height(rt, parent) && !layout_node_uses_content_width(rt, parent) { return }
	record_trace(rt, .Measure, parent.id, trace_format(rt, "parent size depends on child %d: child axes %v map to parent axes %v",
		child_id, child_axes, parent_axes))
	parent_state := rt.measure_states[parent.id]
	if !parent_state.cache_key.valid {
		layout_measure_mark_dirty(rt, parent)
		mark_layout_ancestors(rt, parent.id, parent_axes)
		return
	}
	old_result := parent_state.result
	layout_measure_mark_dirty(rt, parent)
	_ = layout_measure_node(rt, parent, parent_state.cache_key.constraints)
	parent_state = rt.measure_states[parent.id]
	changed_axes := layout_measure_changed_axes(old_result, parent_state.result)
	if changed_axes == {} {
		record_trace(rt, .Measure, parent.id, trace_format(rt, "child size changed on %v; content clamp kept the parent size", parent_axes))
		return
	}
	record_trace(rt, .Measure, parent.id, trace_format(rt, "content size changed on axes %v after child change", changed_axes))
	frontier_note_changed(rt, .Measure, parent.id)
	mark_layout_ancestors(rt, parent.id, changed_axes)
	layout_measure_propagate_parent_size_change(rt, parent.id, changed_axes)
}

// A Row sizes an auto-width, non-growing text leaf from that leaf's own
// natural width: it measures the leaf unbounded, then assigns it the result.
// The retained width constraint is therefore derived from the previous content.
// Replaying it after the content changed would shape the new text at the old
// text's width, and a wider string would wrap. Replay the Row's first,
// unbounded request instead; the parent pass assigns the real width. Authored
// minimum and maximum widths still apply to that request, and explicit,
// grow-allocated, and positioned widths are replayed unchanged
// (test_row_text_replay_keeps_authored_allocated_and_positioned_widths).
// A compressible leaf starts from its natural width too, whether or not it also
// grows, so its last width is as stale as an ordinary leaf's.
layout_measure_retained_replay_constraints :: proc(rt: ^Runtime, node: ^Node, retained: Layout_Constraints) -> Layout_Constraints {
	if rt == nil || node == nil || retained.width.unbounded_max { return retained }
	if !node_has_text_product(node.kind, node.button_presentation) || node.style.width >= 0 { return retained }
	// A positioned child's width comes from its placement, not the Row's flow.
	if positioned_placement_is_valid(node.placement) { return retained }
	parent, ok := rt.nodes[node.parent]
	if !ok || parent == nil || node.parent == 0 { return retained }
	replay := retained
	// Inside a content-width container every flow leaf's width feeds the
	// container's own width, so its retained width is content-derived too.
	// Replay the authored request, as the content-width pass makes it; the
	// container then resizes from the new natural width (#276).
	if parent.scroll_content_width_auto || layout_node_uses_content_width(rt, parent) {
		replay.width = layout_axis_constraint_normalize(node.style.min_width, node.style.max_width)
		return replay
	}
	if layout_child_effective_grow(rt, node, parent.style.direction) > 0 &&
		layout_child_effective_compress_weight(rt, node, parent.style.direction) == 0 { return retained }
	if parent.style.direction != .Row { return retained }
	replay.width = layout_axis_constraint_normalize(0, -1)
	return replay
}

// A dirty node can be measured before layout only when a previous parent pass
// supplied real constraints. New nodes and nodes whose constraints changed
// are measured by their parent during layout instead of receiving a guessed
// unconstrained proposal.
layout_measure_retained_dirty_nodes :: proc(rt: ^Runtime) {
	if rt == nil { return }
	font_changed := rt.text_font_generation_seen != rt.text_engine.font_generation
	if font_changed {
		rt.text_font_generation_seen = rt.text_engine.font_generation
		rt.stats.global_work_by_reason[.Measure_Font_Generation] += 1
		// Font generation changes are intentionally broad: every retained text
		// product may have different glyph metrics. Ordinary dirty work below is
		// drained from the deduplicated queue and never scans rt.order.
		for id in rt.order {
			rt.stats.measure_nodes_examined += 1
			node, ok := rt.nodes[id]
			if !ok || node == nil || !node.active || !node_has_text_product(node.kind, node.button_presentation) { continue }
			layout_measure_mark_dirty(rt, node)
		}
	}
	queue_index := 0
	for queue_index < len(rt.measure_queue) {
		entry := rt.measure_queue[queue_index]
		queue_index += 1
		rt.stats.measure_nodes_examined += 1
		node, ok := rt.nodes[entry.node]
		if !ok || node == nil || !node.measure_queued || node.measure_queue_generation != entry.generation { continue }
		node.measure_queued = false
		id := entry.node
		if !node.active || !node_is_presentation_active(rt, id) { continue }
		state := rt.measure_states[id]
		if !state.cache_key.valid { continue }
		if !dirty_has(node.dirty, .Measure) {
			// An ancestor's content measurement already re-measured this node
			// earlier in the drain. Its size is folded into that ancestor, but
			// when the ancestor is clamped its own size does not change, so the
			// node's placement must still be invalidated here.
			settled_axes := layout_measure_changed_axes(Measure_Result{size=entry.queued_size}, state.result)
			settled_placement := layout_axes_intersection(settled_axes, state.parent_layout_dependencies)
			if settled_placement != {} {
				mark_layout_ancestors(rt, id, settled_placement)
				record_trace(rt, .Layout, node.parent, "child re-measured by an ancestor changed size; parent placement invalidated")
			}
			continue
		}
		old_result := state.result
		constraints := layout_measure_retained_replay_constraints(rt, node, state.cache_key.constraints)
		// A previously wrapped run must not hide a change in natural extent.
		natural := false
		if rt.content_width_declared && constraints.width.unbounded_max && node_has_text_product(node.kind, node.button_presentation) {
			if parent, ok := rt.nodes[node.parent]; ok {
				natural = parent.scroll_content_width_auto || layout_node_uses_content_width(rt, parent)
			}
		}
		_ = layout_measure_node(rt, node, constraints, force_unbounded_text_shape=natural)
		state = rt.measure_states[id]
		changed_axes := layout_measure_changed_axes(old_result, state.result)
		// The Row shares its width from every compressible leaf's natural width.
		// A new natural width that equals the old allocated one still moves the
		// siblings, so size equality proves nothing here.
		if node_has_text_product(node.kind, node.button_presentation) &&
			(node.style.compress_weight > 0 || layout_child_implicit_text_shrink(rt, node, .Row)) {
			if parent, ok := rt.nodes[node.parent]; ok && parent != nil && parent.style.direction == .Row { changed_axes += {.Width} }
		}
		if changed_axes == {} {
			record_trace(rt, .Measure, id, "remeasured result unchanged; parent placement retained")
			continue
		}
		record_trace(rt, .Measure, id, trace_format(rt, "measured output changed on axes %v", changed_axes))
		frontier_note_changed(rt, .Measure, id)
		layout_measure_propagate_parent_size_change(rt, id, changed_axes)
		placement_axes := layout_axes_intersection(changed_axes, state.parent_layout_dependencies)
		if placement_axes != {} {
			mark_layout_ancestors(rt, id, placement_axes)
			record_trace(rt, .Layout, node.parent, "child measurement changed; parent placement invalidated")
		}
	}
	clear(&rt.measure_queue)
}

layout_text_measure_constraints :: proc(rt: ^Runtime, parent: ^Node, child: ^Node, cross_size: f32) -> Layout_Constraints {
	width := layout_axis_constraint_normalize(0, -1)
	height := layout_axis_constraint_normalize(0, -1)
	if child.style.width < 0 && parent.style.direction == .Column {
		assigned_width := clampf(cross_size, child.style.min_width, child.style.max_width)
		width = layout_axis_constraint_normalize(assigned_width, assigned_width)
		if layout_column_text_uses_natural_width(parent, child) {
			width = layout_axis_constraint_normalize(child.style.min_width, assigned_width)
		}
	}
	if child.style.height < 0 && parent.style.direction == .Row {
		if layout_node_uses_content_height(rt, parent) || layout_row_text_uses_natural_height(parent, child) {
			// A content-height Row needs the text's natural wrapped height as an
			// input. Its final cross-axis placement can still stretch the child
			// after the Row has resolved its own height. A Row that aligns text
			// places that same natural height.
			height = layout_axis_constraint_normalize(layout_node_min_height(rt, child), child.style.max_height)
		} else {
			assigned_height := clampf(cross_size, layout_node_min_height(rt, child), child.style.max_height)
			height = layout_axis_constraint_normalize(assigned_height, assigned_height)
		}
	}
	return Layout_Constraints{width=width, height=height}
}

layout_grow_measure_constraints :: proc(rt: ^Runtime, parent: ^Node, child: ^Node, assigned_main, cross_size: f32) -> Layout_Constraints {
	constraints := layout_text_measure_constraints(rt, parent, child, cross_size)
	minimum := layout_axis_minimum(child.style, parent.style.direction)
	if parent.style.direction == .Column { minimum = layout_node_min_height(rt, child) }
	assigned := clampf(assigned_main, minimum, layout_axis_maximum(child.style, parent.style.direction))
	if parent.style.direction == .Row {
		constraints.width = layout_axis_constraint_normalize(assigned, assigned)
	} else {
		constraints.height = layout_axis_constraint_normalize(assigned, assigned)
	}
	return constraints
}

layout_node_finalized_geometry :: proc(rt: ^Runtime, id: Node_ID) -> Finalized_Geometry {
	if rt != nil {
		if geometry, ok := rt.finalized_geometry[id]; ok && geometry.valid { return geometry }
		if node, ok := rt.nodes[id]; ok && node != nil {
			return Finalized_Geometry{bounds=node.bounds, hit_bounds=node.hit_bounds, clip=node.clip, valid=true}
		}
	}
	return {}
}

layout_finalize_node_geometry_for_node :: proc(rt: ^Runtime, node: ^Node) {
	if rt == nil || node == nil { return }
	if !node.active || !node.present {
		delete_key(&rt.finalized_geometry, node.id)
		return
	}
	next_hit_bounds := layout_finalize_rect(node.hit_bounds, rt.presentation_scale_x, rt.presentation_scale_y)
	if previous, had_previous := rt.finalized_geometry[node.id]; !had_previous ||
		!rect_equal(previous.hit_bounds, next_hit_bounds) {
		rt.stats.hit_geometry_updates += 1
	}
	rt.finalized_geometry[node.id] = Finalized_Geometry{
		bounds=layout_finalize_rect(node.bounds, rt.presentation_scale_x, rt.presentation_scale_y),
		hit_bounds=next_hit_bounds,
		clip=layout_finalize_rect(node.clip, rt.presentation_scale_x, rt.presentation_scale_y),
		valid=true,
	}
}

layout_finalize_node_geometry :: proc(rt: ^Runtime) {
	if rt == nil { return }
	for id in rt.order {
		node, ok := rt.nodes[id]
		if !ok || node == nil || !node.active || !node.present { delete_key(&rt.finalized_geometry, id); continue }
		layout_finalize_node_geometry_for_node(rt, node)
	}
}

// display_target retains unsnapped paint geometry. Rebuilding the finalized
// list from it makes repeated DPI changes independent of previous snapping.
layout_finalize_paint_command :: proc(target: Paint_Command, scale_x, scale_y: f32) -> Paint_Command {
	command := target
	command.bounds = layout_finalize_rect(target.bounds, scale_x, scale_y)
	command.clip = layout_finalize_rect(target.clip, scale_x, scale_y)
	if !target.translating { command.translation = translation_snap(target.translation, scale_x, scale_y) }
	return command
}

// translation_snap rounds a resting translation to whole device pixels. Glyphs
// and edges are already placed on whole pixels before the renderer adds the
// translation, so a fraction left here would blur every one of them.
translation_snap :: proc(translation: [2]f32, scale_x, scale_y: f32) -> [2]f32 {
	if translation == {} { return {} }
	sx := scale_x if scale_x > 0 && !math.is_nan(scale_x) && !math.is_inf(scale_x) else 1
	sy := scale_y if scale_y > 0 && !math.is_nan(scale_y) && !math.is_inf(scale_y) else 1
	return {layout_round_nearest(translation[0]*sx)/sx, layout_round_nearest(translation[1]*sy)/sy}
}

// layout_finalize_display_range replaces one contiguous run of an owner's
// retained display commands without touching any other slot. Sparse paint
// updates use it for multi-command nodes: the caller has already recomposed
// the run and verified that its presentation is unchanged, so the run stays in
// place and the finalized list remains aligned with display_target.
//
// Count-changing splices also use this for the changed run only. Snapping is
// per-command (bounds and clip are rounded independently of list position), so
// the commands after the run are moved verbatim and never re-finalized: a shift
// cannot change their device geometry.
layout_finalize_display_range :: proc(
	rt: ^Runtime,
	owner: Node_ID,
	index: int,
	targets: []Paint_Command,
) -> bool {
	if rt == nil || owner == 0 || index < 0 || len(targets) == 0 ||
		len(rt.display_target) != len(rt.display) || index+len(targets) > len(rt.display_target) {
		return false
	}
	for target, offset in targets {
		slot := index + offset
		// Validate the unsnapped target and the replacement. The finalized
		// display mirror is derived, and a count-changing splice publishes slots
		// the mirror has not held before, so it is overwritten unconditionally.
		if target.owner != owner || rt.display_target[slot].owner != owner {
			return false
		}
	}
	// Finalize from the retained unsnapped targets. Never feed rounded
	// presentation geometry into a later scale transition.
	for target, offset in targets {
		slot := index + offset
		rt.display_target[slot] = target
		rt.display[slot] = layout_finalize_paint_command(target, rt.presentation_scale_x, rt.presentation_scale_y)
	}
	presentation_display_written(rt)
	rt.stats.display_commands_finalized += u64(len(targets))
	return true
}

layout_finalize_display_slot :: proc(rt: ^Runtime, owner: Node_ID, index: int, target: Paint_Command) -> bool {
	single := [1]Paint_Command{target}
	return layout_finalize_display_range(rt, owner, index, single[:])
}

layout_finalize_display :: proc(rt: ^Runtime, reason: Retained_Global_Work_Reason) {
	if rt == nil { return }
	rt.stats.global_work_by_reason[reason] += 1
	rt.stats.display_finalization_full_passes += 1
	presentation_display_written(rt)
	clear(&rt.display)
	for target in rt.display_target {
		append(&rt.display, layout_finalize_paint_command(target, rt.presentation_scale_x, rt.presentation_scale_y))
		rt.stats.display_commands_finalized += 1
	}
}

// set_presentation_scale changes only the device-grid finalization. It never
// overwrites Node.bounds, so the next logical solve starts from the same target.
set_presentation_scale :: proc(rt: ^Runtime, scale_x, scale_y: f32) -> bool {
	if rt == nil || scale_x <= 0 || scale_y <= 0 || math.is_nan(scale_x) || math.is_nan(scale_y) ||
		math.is_inf(scale_x) || math.is_inf(scale_y) { return false }
	if rt.presentation_scale_x == scale_x && rt.presentation_scale_y == scale_y { return false }
	rt.presentation_scale_x, rt.presentation_scale_y = scale_x, scale_y
	layout_finalize_node_geometry(rt)
	for id in rt.order {
		if node, ok := rt.nodes[id]; ok { semantic_sync_bounds(rt, node) }
	}
	// Finalized bounds are part of the semantic projection. Publish this
	// presentation-only update immediately so revision-based hosts observe it
	// without waiting for a later application reconciliation.
	_ = semantic_commit(rt)
	layout_finalize_display(rt, .Display_Scale_Change)
	request_presentation(rt, "device-scale finalization changed")
	presentation_publish(rt, {.Device_Scale, .Display_Changed})
	return true
}

layout_parent_placement_axes :: proc(rt: ^Runtime, node: ^Node) -> Layout_Axes {
	if rt == nil || node == nil || node.parent == 0 { return {} }
	parent, ok := rt.nodes[node.parent]
	if !ok || parent == nil { return {} }
	if parent.kind == .Split || parent.kind == .Context_Menu_Overlay { return {} }
	if parent.style.direction == .Row {
		// Row placement consumes child width for following columns and child
		// height for cross-axis bounds/alignment.
		return {.Width, .Height}
	}
	// Column placement consumes child height for following rows and child
	// width for the child's cross-axis bounds/alignment. A width-only change
	// still requires refreshing that parent even though its external size is
	// unaffected.
	return {.Width, .Height}
}
