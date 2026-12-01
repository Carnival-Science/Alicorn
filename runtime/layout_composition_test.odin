#+build !js

package alicorn

import "core:testing"
import "core:fmt"

LAYOUT_COMPOSITION_TEST_FONT :: #load("../assets/fonts/AtkinsonHyperlegibleNext-Variable.ttf")

Layout_Composition_Nodes :: struct {
	boundary_column, panel, column, row, fixed, wrapped, actions, secondary_action, primary_action: Node_ID,
}

layout_composition_test_describe :: proc(rt: ^Runtime, value: string, width: f32 = 210, text_scale: f32 = 1.5) -> Layout_Composition_Nodes {
	rt.viewport = Rect{0, 0, width, 600}
	invalidate_root(rt, "ordinary nested content layout fixture")
	ui, build := begin_frame(rt)
	if !build { return {} }
	ids: Layout_Composition_Nodes
	container_begin(&ui, .Root, key=key_string("layout-composition-root"),
		style=layout_style(.Column, width=width, height=600))
	scope := style_environment_push(&ui, Style_Environment{text_scale=text_scale})
	ids.boundary_column = container_begin(&ui, .Container, key=key_string("layout-composition-boundary-column"),
		style=layout_style(.Column, width=-1, height=LAYOUT_SIZE_FIT_CONTENT, padding=4))
	ids.panel = surface_begin(&ui, .Surface, key=key_string("layout-composition-panel"),
		label="content panel", style=layout_style(.Column, width=-1, height=LAYOUT_SIZE_FIT_CONTENT, padding=8, gap=5))
	// Nested containers keep ordinary -1 main-axis sizing. The explicit fit
	// boundary above should make their natural height come from retained child
	// measurements without requiring every wrapper to repeat the sentinel.
	ids.column = container_begin(&ui, .Container, key=key_string("layout-composition-column"),
		style=layout_style(.Column, width=-1, height=-1, padding=4, gap=3))
	ids.row = container_begin(&ui, .Container, key=key_string("layout-composition-row"),
		style=layout_style(.Row, width=-1, height=-1, gap=4, align=.Center))
	ids.fixed = container_begin(&ui, .Container, key=key_string("layout-composition-fixed"),
		style=layout_style(.Column, width=42, height=22))
	container_end(&ui)
	ids.wrapped = text(&ui, value, key=key_string("layout-composition-wrapped"),
		style=layout_style(.Row, grow=1, min_width=36), text_style=Text_Style{overflow=.Wrap})
	container_end(&ui)
	container_end(&ui)
	ids.actions = container_begin(&ui, .Container, key=key_string("layout-composition-actions"),
		style=layout_style(.Row, width=-1, height=32, gap=8, justify=.End))
	ids.secondary_action = container_begin(&ui, .Container, key=key_string("layout-composition-cancel"),
		style=layout_style(.Row, width=72, height=26))
	container_end(&ui)
	ids.primary_action = container_begin(&ui, .Container, key=key_string("layout-composition-confirm"),
		style=layout_style(.Row, width=82, height=26))
	container_end(&ui)
	container_end(&ui)
	surface_end(&ui)
	container_end(&ui)
	style_environment_pop(&ui, scope)
	container_end(&ui)
	end_frame(&ui)
	return ids
}

@(test)
test_fit_content_surface_composes_through_auto_column_and_wrapped_row :: proc(t: ^testing.T) {
	rt := new_runtime(Rect{0, 0, 210, 600})
	defer destroy_runtime(&rt)
	if !text_engine_load_font(&rt.text_engine, LAYOUT_COMPOSITION_TEST_FONT) {
		testing.expect(t, false, "layout composition fixture font should load")
		return
	}
	long := "A wrapped row inside a naturally sized column should keep every line visible when its outer panel measures content."
	ids := layout_composition_test_describe(&rt, long, width=210, text_scale=1.5)
	if !testing.expect(t, ids.boundary_column != 0 && ids.panel != 0 && ids.column != 0 && ids.row != 0 && ids.fixed != 0 && ids.wrapped != 0 && ids.actions != 0 && ids.primary_action != 0,
		"the fit-content Column, dialog surface, nested Column, Row, fixed item, wrapped text and action row should all be retained") { return }

	boundary_column, panel, column, row := rt.nodes[ids.boundary_column], rt.nodes[ids.panel], rt.nodes[ids.column], rt.nodes[ids.row]
	wrapped := rt.nodes[ids.wrapped]
	initial_line_count := len(wrapped.text_run.lines)
	content_column_height := row.bounds.h + 8
	want_panel_height := content_column_height + 5 + 32 + 16
	testing.expect(t, len(wrapped.text_run.lines) > 1,
		"the Row child should be shaped at its allocated width and wrap in the compact panel")
	testing.expect(t, row.bounds.h == maxf(rt.nodes[ids.fixed].bounds.h, wrapped.bounds.h),
		fmt.tprintf("an auto-height Row should use its tallest measured child instead of a generic one-line estimate (row=%.1f fixed=%.1f text=%.1f)", row.bounds.h, rt.nodes[ids.fixed].bounds.h, wrapped.bounds.h))
	testing.expect(t, column.bounds.h == content_column_height && panel.bounds.h == want_panel_height,
		fmt.tprintf("natural height should compose from wrapped Row through Column into the fit-content surface (column=%.1f want=%.1f panel=%.1f want=%.1f)", column.bounds.h, content_column_height, panel.bounds.h, want_panel_height))
	testing.expect(t, boundary_column.bounds.h == panel.bounds.h+8 && panel.bounds.y == boundary_column.bounds.y+4,
		"the semantic panel should fit inside the outer fit-content Column with its authored padding")
	testing.expect(t, rt.nodes[ids.actions].bounds.y == column.bounds.y+column.bounds.h+5 &&
		rt.nodes[ids.actions].bounds.h == 32 && rt.nodes[ids.primary_action].bounds.w == 82,
		"dialog actions should follow the measured content at their authored size")
	testing.expect(t, wrapped.bounds.y >= row.bounds.y && wrapped.bounds.y+wrapped.bounds.h <= row.bounds.y+row.bounds.h,
		"the wrapped text should remain inside the measured Row without clipping or overflow")

	// Shrinking content and re-expanding it must preserve identities and match a
	// clean runtime. This catches stale natural-size cache entries.
	initial_panel_height := panel.bounds.h
	short := layout_composition_test_describe(&rt, "Short label", width=210, text_scale=1.5)
	testing.expect(t, len(rt.nodes[short.wrapped].text_run.lines) == 1,
		fmt.tprintf("shortened fixture text should re-shape to one line, got %d", len(rt.nodes[short.wrapped].text_run.lines)))
	testing.expect(t, short == ids && rt.nodes[short.panel].bounds.h < initial_panel_height,
		"shrinking wrapped content should preserve identities and shrink the dialog")
	wide := layout_composition_test_describe(&rt, long, width=320, text_scale=1.5)
	testing.expect(t, wide == ids && len(rt.nodes[wide.wrapped].text_run.lines) < initial_line_count && rt.nodes[wide.panel].bounds.h < initial_panel_height,
		"resizing a compact dialog wider should reflow enlarged text and reduce its natural height")
	fresh := new_runtime(Rect{0, 0, 320, 600})
	defer destroy_runtime(&fresh)
	_ = text_engine_load_font(&fresh.text_engine, LAYOUT_COMPOSITION_TEST_FONT)
	fresh_ids := layout_composition_test_describe(&fresh, long, width=320, text_scale=1.5)
	testing.expect(t, fresh_ids == ids && layout_allocation_test_geometry_matches(&rt, &fresh),
		"content reflow after resize should match a fresh layout, including bounds, clips and retained measures")
	settled := rt.stats
	_, rebuild := begin_frame(&rt)
	testing.expect(t, !rebuild && rt.stats.measure_requests == settled.measure_requests &&
		rt.stats.layout_nodes_visited == settled.layout_nodes_visited,
		"settled composition should return to zero measurement and layout work")
}

@(test)
test_fit_content_column_allocates_a_bounded_scroll_region_child :: proc(t: ^testing.T) {
	rt := new_runtime(Rect{0, 0, 320, 240})
	defer destroy_runtime(&rt)
	invalidate_root(&rt, "fit-content scroll child geometry fixture")
	ui, build := begin_frame(&rt)
	if !build { testing.expect(t, false, "new runtime should request its first description"); return }
	container_begin(&ui, .Root, key=key_string("fit-scroll-composition-root"), style=layout_style(.Column, width=320, height=240))
	panel := surface_begin(&ui, .Surface, key=key_string("fit-scroll-composition-panel"),
		style=layout_style(.Column, width=280, height=LAYOUT_SIZE_FIT_CONTENT, padding=8, gap=6))
	region := scroll_region_begin(&ui, key=key_string("fit-scroll-composition-region"),
		content_height=180, style=layout_style(.Column, width=-1, height=LAYOUT_SIZE_FIT_CONTENT, max_height=64, clip=true),
		axes=.Vertical, scrollbars=.Hidden, label="bounded content region")
	text(&ui, "visible scroll content", key=key_string("fit-scroll-composition-text"), style=layout_style(height=24))
	scroll_region_end(&ui)
	tail := container_begin(&ui, .Container, key=key_string("fit-scroll-composition-tail"), style=layout_style(.Column, height=20))
	container_end(&ui)
	surface_end(&ui)
	container_end(&ui)
	end_frame(&ui)

	panel_node, panel_ok := rt.nodes[panel]
	region_node, region_ok := rt.nodes[region.id]
	tail_node, tail_ok := rt.nodes[tail]
	testing.expect(t, panel_ok && region_ok && tail_ok, "panel, scroll region and trailing sibling should be retained")
	if panel_ok && region_ok && tail_ok {
		testing.expect(t, region_node.bounds.h == 64 && region_node.scroll_viewport_height == 64,
			"the parent should allocate the fit-content Scroll_Region's max-capped viewport as its actual bounds")
		testing.expect(t, region_node.scroll_content_height == 180 && tail_node.bounds.y == region_node.bounds.y+64+6,
			"the logical scroll extent should remain independent from the viewport and following sibling position")
		testing.expect(t, panel_node.bounds.h == 64+6+20+16,
			"the enclosing fit-content surface should measure the bounded viewport, gap, sibling and padding")
	}
}

@(test)
test_positioned_child_does_not_contribute_to_fit_content_surface_height :: proc(t: ^testing.T) {
	rt := new_runtime(Rect{0, 0, 260, 240})
	defer destroy_runtime(&rt)
	invalidate_root(&rt, "positioned child fit-content owner fixture")
	ui, build := begin_frame(&rt)
	if !build { testing.expect(t, false, "new runtime should request its first description"); return }
	container_begin(&ui, .Root, key=key_string("positioned-fit-root"), style=layout_style(.Column, width=260, height=240))
	owner := surface_begin(&ui, .Surface, key=key_string("positioned-fit-owner"),
		style=layout_style(.Column, width=220, height=LAYOUT_SIZE_FIT_CONTENT, padding=6))
	flow := container_begin(&ui, .Container, key=key_string("positioned-fit-flow"), style=layout_style(.Column, height=24))
	container_end(&ui)
	decoration := container_begin(&ui, .Container, key=key_string("positioned-fit-decoration"),
		style=layout_style(.Column, width=40, height=80))
	container_end(&ui)
	_ = position_child(&ui, decoration, positioned(0, 0))
	surface_end(&ui)
	container_end(&ui)
	end_frame(&ui)
	owner_node, owner_ok := rt.nodes[owner]
	flow_node, flow_ok := rt.nodes[flow]
	decoration_node, decoration_ok := rt.nodes[decoration]
	testing.expect(t, owner_ok && flow_ok && decoration_ok, "surface owner, flow child and positioned decoration should be retained")
	if owner_ok && flow_ok && decoration_ok {
		testing.expect(t, owner_node.bounds.h == 36 && flow_node.bounds.y == owner_node.bounds.y+6,
			"the fit-content surface should contain its 24-unit flow child plus padding")
		testing.expect(t, decoration_node.bounds.h == 80 && decoration_node.bounds.y == owner_node.bounds.y+6,
			"a positioned child should resolve inside the final owner without affecting its natural size")
	}
}

Layout_Composition_Policy_Nodes :: struct {
	boundary, column, nested_row, first, second, sidebar, tail: Node_ID,
}

layout_composition_test_geometry_matches :: proc(a, b: ^Runtime) -> bool {
	if len(a.order) != len(b.order) { return false }
	for index in 0..<len(a.order) {
		a_id, b_id := a.order[index], b.order[index]
		a_node, a_ok := a.nodes[a_id]
		b_node, b_ok := b.nodes[b_id]
		if !a_ok || !b_ok || a_node.bounds != b_node.bounds { return false }
		a_geometry, a_geometry_ok := a.finalized_geometry[a_id]
		b_geometry, b_geometry_ok := b.finalized_geometry[b_id]
		if !a_geometry_ok || !b_geometry_ok || a_geometry.bounds != b_geometry.bounds || a_geometry.clip != b_geometry.clip { return false }
	}
	return true
}

layout_composition_policy_describe :: proc(rt: ^Runtime, boundary_height: f32) -> Layout_Composition_Policy_Nodes {
	rt.viewport = Rect{0, 0, 300, 240}
	invalidate_root(rt, "fit-content policy transition fixture")
	ui, build := begin_frame(rt)
	if !build { return {} }
	ids: Layout_Composition_Policy_Nodes
	container_begin(&ui, .Root, key=key_string("layout-policy-root"), style=layout_style(.Column, width=300, height=240, gap=10))
	ids.boundary = container_begin(&ui, .Container, key=key_string("layout-policy-boundary"),
		style=layout_style(.Row, width=260, height=boundary_height, padding=6, gap=8, align=.Stretch))
	ids.column = container_begin(&ui, .Container, key=key_string("layout-policy-column"),
		style=layout_style(.Column, width=190, height=-1, padding=4, gap=3))
	ids.nested_row = container_begin(&ui, .Container, key=key_string("layout-policy-nested-row"),
		style=layout_style(.Row, height=-1, gap=4))
	ids.first = container_begin(&ui, .Container, key=key_string("layout-policy-first"), style=layout_style(.Column, width=48, height=22))
	container_end(&ui)
	ids.second = container_begin(&ui, .Container, key=key_string("layout-policy-second"), style=layout_style(.Column, width=64, height=36))
	container_end(&ui)
	container_end(&ui)
	container_end(&ui)
	ids.sidebar = container_begin(&ui, .Container, key=key_string("layout-policy-sidebar"), style=layout_style(.Column, width=44, height=84))
	container_end(&ui)
	container_end(&ui)
	ids.tail = container_begin(&ui, .Container, key=key_string("layout-policy-tail"), style=layout_style(.Column, height=18))
	container_end(&ui)
	container_end(&ui)
	end_frame(&ui)
	return ids
}

@(test)
test_fit_content_policy_transitions_restore_ordinary_row_stretch_and_match_fresh_runtime :: proc(t: ^testing.T) {
	rt := new_runtime(Rect{0, 0, 300, 240})
	defer destroy_runtime(&rt)
	fit := layout_composition_policy_describe(&rt, LAYOUT_SIZE_FIT_CONTENT)
	if !testing.expect(t, fit.boundary != 0 && fit.column != 0 && fit.nested_row != 0 && fit.tail != 0,
		"the fit-content policy fixture should retain all keyed descendants") { return }
	fit_column_height := rt.nodes[fit.column].bounds.h
	fit_nested_height := rt.nodes[fit.nested_row].bounds.h
	fit_boundary_height := rt.nodes[fit.boundary].bounds.h
	testing.expect(t, fit_column_height < fit_boundary_height && fit_nested_height == 36,
		"the fit-content Row should use natural nested Column and Row heights")

	fixed := layout_composition_policy_describe(&rt, 150)
	fixed_boundary := rt.nodes[fixed.boundary]
	fixed_column := rt.nodes[fixed.column]
	fixed_nested := rt.nodes[fixed.nested_row]
	inner_height := fixed_boundary.bounds.h-2*rt.nodes[fixed.boundary].style.padding
	testing.expect(t, fixed == fit && fixed_column.bounds.h == inner_height,
		"switching the same retained Row to fixed height should restore ordinary cross-axis stretch")
	testing.expectf(t, fixed_nested.bounds.h == 24 && rt.nodes[fixed.tail].bounds.y == fixed_boundary.bounds.y+fixed_boundary.bounds.h+10,
		"fixed sizing should restore ordinary 24-unit Row intrinsic height and place the following sibling after the boundary (column=%.1f nested=%.1f tail_y=%.1f boundary_bottom=%.1f)",
		fixed_column.bounds.h, fixed_nested.bounds.h, rt.nodes[fixed.tail].bounds.y,
		fixed_boundary.bounds.y+fixed_boundary.bounds.h)
	fresh := new_runtime(Rect{0, 0, 300, 240})
	defer destroy_runtime(&fresh)
	fresh_fixed := layout_composition_policy_describe(&fresh, 150)
	testing.expectf(t, fresh_fixed == fixed && layout_composition_test_geometry_matches(&rt, &fresh),
		"the fixed policy transition should match fresh geometry (column %.1f/%.1f nested %.1f/%.1f first %.1f/%.1f second %.1f/%.1f)",
		fixed_column.bounds.h, fresh.nodes[fresh_fixed.column].bounds.h,
		fixed_nested.bounds.h, fresh.nodes[fresh_fixed.nested_row].bounds.h,
		rt.nodes[fixed.first].bounds.h, fresh.nodes[fresh_fixed.first].bounds.h,
		rt.nodes[fixed.second].bounds.h, fresh.nodes[fresh_fixed.second].bounds.h)

	fit_again := layout_composition_policy_describe(&rt, LAYOUT_SIZE_FIT_CONTENT)
	testing.expect(t, fit_again == fit && rt.nodes[fit_again.boundary].bounds.h == fit_boundary_height &&
		rt.nodes[fit_again.column].bounds.h == fit_column_height && rt.nodes[fit_again.nested_row].bounds.h == fit_nested_height,
		"switching the retained Row back to fit-content should restore natural measurements without stale fixed geometry")
	fresh_fit := new_runtime(Rect{0, 0, 300, 240})
	defer destroy_runtime(&fresh_fit)
	fresh_fit_ids := layout_composition_policy_describe(&fresh_fit, LAYOUT_SIZE_FIT_CONTENT)
	testing.expect(t, layout_composition_test_geometry_matches(&rt, &fresh_fit),
		"the return to fit-content should match a fresh runtime")
}

Layout_Composition_Test_Mode :: enum { Alternating, Row_Heavy }

layout_composition_test_direction :: proc(mode: Layout_Composition_Test_Mode, depth, level: int) -> Layout_Direction {
	if mode == .Row_Heavy {
		if level == depth-1 { return .Column }
		return .Row
	}
	return .Column if level%2 == 0 else .Row
}

Layout_Composition_Test_Work :: struct {
	measure_executed: u64,
	signature_nodes_visited: u64,
	signature_children_examined: u64,
	content_scope_checks: u64,
}

layout_composition_test_work :: proc(depth: int, mode: Layout_Composition_Test_Mode) -> Layout_Composition_Test_Work {
	rt := new_runtime(Rect{0, 0, 720, 800})
	ui, build := begin_frame(&rt)
	if !build { destroy_runtime(&rt); return {} }
	container_begin(&ui, .Root, key=key_string("layout-scaling-root"), style=layout_style(.Column, width=720, height=800))
	container_begin(&ui, .Container, key=key_string("layout-scaling-boundary"),
		style=layout_style(.Column, width=-1, height=LAYOUT_SIZE_FIT_CONTENT, padding=4, gap=2))
	for level in 0..<depth {
		direction := layout_composition_test_direction(mode, depth, level)
		parent_direction := Layout_Direction.Column
		if level > 0 { parent_direction = layout_composition_test_direction(mode, depth, level-1) }
		grow: f32 = 0
		if parent_direction == .Row { grow = 1 }
		container_begin(&ui, .Container, key=key_pair(u64(level+1), 0xC0240),
			style=layout_style(direction, width=-1, height=-1, grow=grow, padding=1, gap=1))
	}
	leaf_grow: f32 = 0
	if layout_composition_test_direction(mode, depth, depth-1) == .Row { leaf_grow = 1 }
	container_begin(&ui, .Container, key=key_string("layout-scaling-leaf"),
		style=layout_style(.Column, width=44, height=16, grow=leaf_grow))
	container_end(&ui)
	for reverse in 0..<depth {
		level := depth-1-reverse
		parent_direction := layout_composition_test_direction(mode, depth, level)
		tail_width := f32(14)
		if parent_direction == .Column { tail_width = -1 }
		container_begin(&ui, .Container, key=key_pair(u64(level+1), 0x51DE),
			style=layout_style(.Column, width=tail_width, height=10))
		container_end(&ui)
		container_end(&ui)
	}
	container_end(&ui)
	container_end(&ui)
	end_frame(&ui)
	result := Layout_Composition_Test_Work{
		measure_executed=rt.stats.measure_nodes_executed,
		signature_nodes_visited=rt.stats.measure_signature_nodes_visited,
		signature_children_examined=rt.stats.measure_signature_children_examined,
		content_scope_checks=rt.stats.measure_content_scope_checks,
	}
	destroy_runtime(&rt)
	return result
}

layout_composition_test_measure_count :: proc(depth: int, mode: Layout_Composition_Test_Mode) -> u64 {
	return layout_composition_test_work(depth, mode).measure_executed
}

@(test)
test_nested_fit_content_measurement_work_does_not_grow_exponentially :: proc(t: ^testing.T) {
	for mode in Layout_Composition_Test_Mode {
		work8 := layout_composition_test_work(8, mode)
		work16 := layout_composition_test_work(16, mode)
		work32 := layout_composition_test_work(32, mode)
		testing.expectf(t, work16.measure_executed > 0 && work32.measure_executed > 0 &&
			work16.measure_executed <= work8.measure_executed*5 && work32.measure_executed <= work16.measure_executed*5,
			"nested content Rows should avoid repeated uncompressed-grow subtree measurement (%v: depth 8=%d, 16=%d, 32=%d)",
			mode, work8.measure_executed, work16.measure_executed, work32.measure_executed)
		testing.expectf(t, work16.signature_nodes_visited > 0 &&
			work32.signature_nodes_visited <= work16.signature_nodes_visited*4 &&
			work32.signature_children_examined <= work16.signature_children_examined*4 &&
			work32.content_scope_checks <= work16.content_scope_checks*4,
			"recursive signature and content-scope work must stay within the measured 4x depth-doubling ceiling (%v: nodes %d/%d, children %d/%d, scope %d/%d)",
			mode,
			work16.signature_nodes_visited, work32.signature_nodes_visited,
			work16.signature_children_examined, work32.signature_children_examined,
			work16.content_scope_checks, work32.content_scope_checks)
	}
}

layout_composition_test_wide_content_work :: proc(child_count: int) -> Layout_Composition_Test_Work {
	height := f32(child_count*12+32)
	rt := new_runtime(Rect{0, 0, 320, height})
	ui, build := begin_frame(&rt)
	if !build { destroy_runtime(&rt); return {} }
	container_begin(&ui, .Root, key=key_string("layout-wide-root"), style=layout_style(.Column, width=320, height=height))
	container_begin(&ui, .Container, key=key_string("layout-wide-fit-boundary"),
		style=layout_style(.Column, width=-1, height=LAYOUT_SIZE_FIT_CONTENT, padding=1))
	for index in 0..<child_count {
		container_begin(&ui, .Container, key=key_pair(u64(index+1), 0x2651),
			style=layout_style(.Column, width=-1, height=8))
		container_end(&ui)
	}
	container_end(&ui)
	container_end(&ui)
	end_frame(&ui)
	result := Layout_Composition_Test_Work{
		measure_executed=rt.stats.measure_nodes_executed,
		signature_nodes_visited=rt.stats.measure_signature_nodes_visited,
		signature_children_examined=rt.stats.measure_signature_children_examined,
		content_scope_checks=rt.stats.measure_content_scope_checks,
	}
	destroy_runtime(&rt)
	return result
}

@(test)
test_content_signature_walk_scales_with_wide_realized_children :: proc(t: ^testing.T) {
	work256 := layout_composition_test_wide_content_work(256)
	work512 := layout_composition_test_wide_content_work(512)
	work1024 := layout_composition_test_wide_content_work(1024)
	testing.expectf(t, work256.signature_children_examined > 0 &&
		work512.signature_children_examined <= work256.signature_children_examined*3 &&
		work1024.signature_children_examined <= work512.signature_children_examined*3,
		"wide fit-content signature scans should stay proportional to realized children (256=%d, 512=%d, 1024=%d)",
		work256.signature_children_examined, work512.signature_children_examined, work1024.signature_children_examined)
	testing.expectf(t, work1024.signature_nodes_visited <= 8,
		"flat fit-content rows should not recursively visit each fixed-height child (signature nodes=%d)",
		work1024.signature_nodes_visited)
}

@(test)
test_fixed_height_description_skips_signatures_and_settles_idle :: proc(t: ^testing.T) {
	rt := new_runtime(Rect{0, 0, 320, 200})
	defer destroy_runtime(&rt)
	ui, build := begin_frame(&rt)
	if !build { return }
	container_begin(&ui, .Root, key=key_string("layout-fixed-root"), style=layout_style(.Column, width=320, height=200))
	_ = button(&ui, "Apply", key=key_string("layout-fixed-button"), style=layout_style(.Row, width=120, height=36))
	container_end(&ui)
	end_frame(&ui)
	stats := rt.stats
	testing.expect(t, stats.measure_signature_nodes_visited == 0 && stats.measure_signature_children_examined == 0,
		"fixed-height controls should not walk content signatures")
	idle_ui, should_build := begin_frame(&rt)
	if should_build { end_frame(&idle_ui) }
	testing.expect(t, !should_build && rt.stats.measure_signature_nodes_visited == stats.measure_signature_nodes_visited &&
		rt.stats.measure_signature_children_examined == stats.measure_signature_children_examined &&
		rt.stats.measure_nodes_executed == stats.measure_nodes_executed,
		"a settled fixed-height description should schedule no measurement or signature work")
}
