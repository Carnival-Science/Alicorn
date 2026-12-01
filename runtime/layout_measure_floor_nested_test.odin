#+build !js

package alicorn

import "core:testing"

// Review follow-up (PR #267, P1). A floor hit retains the latest request on
// the hit node only; its descendants keep the constraints of their last
// measurement. These fixtures raise and lower a nested content parent's height
// maximum through floor hits, then grow or shrink a descendant through the
// retained text-edit path (dirty measurement replays retained constraints),
// and compare every step with a fresh runtime.

Layout_Floor_Nested_Nodes :: struct {
	frame, content, outer, inner, field: Node_ID,
}

layout_floor_nested_describe :: proc(rt: ^Runtime, buffer: ^Text_Field_Buffer, frame_height: f32) -> Layout_Floor_Nested_Nodes {
	invalidate_root(rt, "nested height maximum floor fixture")
	ui, build := begin_frame(rt)
	if !build { return {} }
	ids: Layout_Floor_Nested_Nodes
	container_begin(&ui, .Root, key=key_string("floor-nested-root"), style=layout_style(.Column, width=300, height=700))
	ids.frame = container_begin(&ui, .Container, key=key_string("floor-nested-frame"),
		style=layout_style(.Column, width=260, height=frame_height, padding=4))
	ids.content = container_begin(&ui, .Container, key=key_string("floor-nested-content"),
		style=layout_style(.Column, width=-1, height=LAYOUT_SIZE_FIT_CONTENT, padding=3, gap=2))
	ids.outer = container_begin(&ui, .Container, key=key_string("floor-nested-outer"),
		style=layout_style(.Column, width=-1, height=-1, padding=2, gap=2))
	ids.inner = container_begin(&ui, .Container, key=key_string("floor-nested-inner"),
		style=layout_style(.Row, width=-1, height=-1, padding=1, gap=2))
	field := text_field_controlled(&ui, buffer, key=key_string("floor-nested-field"),
		style=layout_style(.Row, grow=1, min_width=32), text_style=Text_Style{overflow=.Wrap})
	ids.field = field.node
	container_begin(&ui, .Container, key=key_string("floor-nested-tail"), style=layout_style(.Column, width=14, height=10))
	container_end(&ui)
	container_end(&ui)
	container_begin(&ui, .Container, key=key_string("floor-nested-after"), style=layout_style(.Column, width=-1, height=12))
	container_end(&ui)
	container_end(&ui)
	container_end(&ui)
	container_end(&ui)
	container_end(&ui)
	end_frame(&ui)
	return ids
}

layout_floor_measured_results_match :: proc(a, b: ^Runtime) -> bool {
	if len(a.order) != len(b.order) { return false }
	for index in 0..<len(a.order) {
		a_state, a_ok := a.measure_states[a.order[index]]
		b_state, b_ok := b.measure_states[b.order[index]]
		if a_ok != b_ok || (a_ok && a_state.result.size != b_state.result.size) { return false }
	}
	return true
}

layout_floor_nested_compare :: proc(t: ^testing.T, rt: ^Runtime, buffer: ^Text_Field_Buffer, frame_height: f32, label: string) {
	fresh := new_runtime(Rect{0, 0, 300, 700})
	defer destroy_runtime(&fresh)
	_ = text_engine_load_font(&fresh.text_engine, LAYOUT_FLOOR_TEST_FONT)
	fresh_buffer, _ := text_field_buffer_init(string(buffer.text[:]), fresh.persistent_allocator)
	defer text_field_buffer_destroy(&fresh_buffer)
	fresh_ids := layout_floor_nested_describe(&fresh, &fresh_buffer, frame_height)
	testing.expectf(t, layout_composition_test_geometry_matches(rt, &fresh) && layout_floor_measured_results_match(rt, &fresh),
		"%s (frame %.0f) must match a fresh runtime: retained content %.1f outer %.1f inner %.1f, fresh content %.1f outer %.1f inner %.1f",
		label, frame_height,
		rt.nodes[fresh_ids.content].bounds.h, rt.nodes[fresh_ids.outer].bounds.h, rt.nodes[fresh_ids.inner].bounds.h,
		fresh.nodes[fresh_ids.content].bounds.h, fresh.nodes[fresh_ids.outer].bounds.h, fresh.nodes[fresh_ids.inner].bounds.h)
}

layout_floor_nested_replace_text :: proc(t: ^testing.T, rt: ^Runtime, field: Node_ID, value: string) {
	testing.expect(t, focus(rt, field), "nested fixture field should focus")
	length := 0
	if node, ok := rt.nodes[field]; ok { length = len(node.text) }
	if length > 0 {
		_ = set_text_selection(rt, field, 0, length)
		removed := process_text_edit(rt, field, Text_Edit{.Backspace, ""})
		text_change_destroy(rt, &removed)
	}
	change := process_text_edit(rt, field, Text_Edit{.Insert, value})
	testing.expect(t, change.changed, "nested fixture edit should apply through the retained edit path")
	text_change_destroy(rt, &change)
}

// Under today's rules a content child receives its parent's outer maximum and
// the parent's natural height includes the child plus padding, so a clamped
// child implies a clamped parent. The child-floor aggregation is the guard for
// any future rule that hands a child a tighter maximum; exercise it directly
// by forcing a clamp-sensitive child under an unclamped parent.
@(test)
test_height_max_floor_is_invalid_when_any_flow_child_is_clamp_sensitive :: proc(t: ^testing.T) {
	rt := new_runtime(Rect{0, 0, 240, 400})
	defer destroy_runtime(&rt)
	ids := layout_floor_test_describe(&rt, 240, 30)
	content := rt.nodes[ids.content]
	parent_state := rt.measure_states[ids.content]
	floor, valid := layout_measure_height_max_floor(&rt, content, parent_state.cache_key.constraints,
		parent_state.result.size.height, true)
	testing.expect(t, valid && floor == parent_state.result.size.height,
		"an unclamped parent with unclamped children keeps its natural height as the floor")

	child := rt.nodes[ids.second]
	tight := rt.measure_states[ids.second].cache_key.constraints
	tight.height = layout_axis_constraint_normalize(0, 10)
	_ = layout_measure_node(&rt, child, tight)
	testing.expect(t, !rt.measure_states[ids.second].height_max_floor_valid, "a clamped child is clamp-sensitive")
	_, valid = layout_measure_height_max_floor(&rt, content, parent_state.cache_key.constraints,
		parent_state.result.size.height, true)
	testing.expect(t, !valid, "any clamp-sensitive flow child makes the parent exact-match only")
	_, valid = layout_measure_height_max_floor(&rt, content, parent_state.cache_key.constraints,
		parent_state.result.size.height, false)
	testing.expect(t, valid, "a node that does not measure flow children ignores their floors")
}

@(test)
test_floor_hit_descendant_growth_matches_fresh_runtime_in_both_directions :: proc(t: ^testing.T) {
	SHORT :: "Brief"
	LONG :: "This committed edit wraps the note across many lines, so the nested auto-height Row and Column grow past the maximum they were last measured against while their content parent reuses a floor hit."
	LONGER :: LONG + " More text keeps growing the nested subtree until the reduced frame maximum must clamp the content parent instead of letting it reuse its retained measurement."
	rt := new_runtime(Rect{0, 0, 300, 700})
	defer destroy_runtime(&rt)
	_ = text_engine_load_font(&rt.text_engine, LAYOUT_FLOOR_TEST_FONT)
	buffer, _ := text_field_buffer_init(SHORT, rt.persistent_allocator)
	defer text_field_buffer_destroy(&buffer)

	ids := layout_floor_nested_describe(&rt, &buffer, 120)
	layout_floor_nested_compare(t, &rt, &buffer, 120, "initial short note")
	short_content := rt.nodes[ids.content].bounds.h
	short_outer := rt.measure_states[ids.outer]

	// Raise the content parent's maximum. Its natural height is unchanged, so
	// it reuses its result through a floor hit; descendants keep older
	// constraints.
	hits := rt.stats.measure_cache_hits
	ids = layout_floor_nested_describe(&rt, &buffer, 480)
	content_state := rt.measure_states[ids.content]
	testing.expect(t, rt.stats.measure_cache_hits > hits && rt.nodes[ids.content].bounds.h == short_content,
		"raising the frame should reuse the unclamped content measurement")
	testing.expect(t, content_state.height_max_floor_valid && !content_state.cache_key.constraints.height.unbounded_max &&
		content_state.cache_key.constraints.height.max > short_outer.cache_key.constraints.height.max,
		"the floor hit retains the raised maximum on the content parent only")
	layout_floor_nested_compare(t, &rt, &buffer, 480, "raised maximum")

	// The descendant now grows past the maximum its ancestors were last
	// measured against, but stays within the raised frame.
	outer_before := rt.measure_states[ids.outer]
	layout_floor_nested_replace_text(t, &rt, ids.field, LONG)
	ids = layout_floor_nested_describe(&rt, &buffer, 480)
	outer_after := rt.measure_states[ids.outer]
	testing.expectf(t, !outer_before.cache_key.constraints.height.unbounded_max &&
		outer_after.result.size.height > outer_before.cache_key.constraints.height.max,
		"the fixture must grow the nested Column (%.1f) past its previously retained maximum (%.1f)",
		layout_unit_to_f32(outer_after.result.size.height), layout_unit_to_f32(outer_before.cache_key.constraints.height.max))
	testing.expect(t, rt.nodes[ids.content].bounds.h > short_content, "content parent size must follow the descendant growth")
	layout_floor_nested_compare(t, &rt, &buffer, 480, "descendant growth after a raised-maximum floor hit")

	// Reverse: lower the maximum through another floor hit (still above the
	// natural height), then grow the descendant beyond the lowered maximum.
	grown := rt.nodes[ids.content].bounds.h
	lowered := grown+8+20
	hits = rt.stats.measure_cache_hits
	ids = layout_floor_nested_describe(&rt, &buffer, lowered)
	testing.expect(t, rt.stats.measure_cache_hits > hits && rt.nodes[ids.content].bounds.h == grown,
		"lowering the frame to just above the natural height should still reuse through the floor")
	layout_floor_nested_compare(t, &rt, &buffer, lowered, "lowered maximum")
	layout_floor_nested_replace_text(t, &rt, ids.field, LONGER)
	ids = layout_floor_nested_describe(&rt, &buffer, lowered)
	testing.expectf(t, rt.nodes[ids.content].bounds.h == lowered-8,
		"descendant growth beyond the lowered maximum must clamp the content parent to the frame's inner height (%.1f, got %.1f)",
		lowered-8, rt.nodes[ids.content].bounds.h)
	layout_floor_nested_compare(t, &rt, &buffer, lowered, "descendant growth beyond a lowered maximum")

	// Shrink the descendant again (clamped -> unclamped) and restore the frame.
	layout_floor_nested_replace_text(t, &rt, ids.field, SHORT)
	ids = layout_floor_nested_describe(&rt, &buffer, lowered)
	layout_floor_nested_compare(t, &rt, &buffer, lowered, "descendant shrink after a clamp")
	ids = layout_floor_nested_describe(&rt, &buffer, 120)
	testing.expect(t, rt.nodes[ids.content].bounds.h == short_content, "the short note restores its original content height")
	layout_floor_nested_compare(t, &rt, &buffer, 120, "restored frame")
}
