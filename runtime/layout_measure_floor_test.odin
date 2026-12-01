#+build !js

package alicorn

import "core:testing"

// Issue #265: a content child is measured by its fit-content parent against
// the parent's outer height maximum and again by layout against the parent's
// inner space. Exact constraint matching made those requests miss on every
// pass, remeasuring each subtree at every ancestor (O(nodes x depth)). The
// retained height-maximum floor reuses clamp-insensitive results instead.

@(test)
test_deep_fit_content_measurement_is_linear_in_realized_nodes :: proc(t: ^testing.T) {
	for mode in Layout_Composition_Test_Mode {
		measure16 := layout_composition_test_measure_count(16, mode)
		measure32 := layout_composition_test_measure_count(32, mode)
		// Root + boundary + leaf + one container and one tail sibling per level.
		nodes32 := u64(3+2*32)
		testing.expectf(t, measure32 > 0 && measure32 <= 2*nodes32,
			"depth-32 %v initial measurement should stay proportional to realized nodes: %d measures for %d nodes",
			mode, measure32, nodes32)
		testing.expectf(t, measure16 > 0 && measure32 <= measure16*3,
			"doubling %v depth should roughly double measurement work, not quadruple it (depth 16=%d, 32=%d)",
			mode, measure16, measure32)
	}
}

Layout_Floor_Test_Nodes :: struct {
	frame, content, first, second, third: Node_ID,
}

// A fixed-height frame supplies a bounded height maximum to a fit-content
// Column. The frame height and child heights choose whether that maximum
// clamps the content.
layout_floor_test_describe :: proc(rt: ^Runtime, frame_height, child_height: f32) -> Layout_Floor_Test_Nodes {
	invalidate_root(rt, "height maximum floor fixture")
	ui, build := begin_frame(rt)
	if !build { return {} }
	ids: Layout_Floor_Test_Nodes
	container_begin(&ui, .Root, key=key_string("floor-root"), style=layout_style(.Column, width=240, height=400))
	ids.frame = container_begin(&ui, .Container, key=key_string("floor-frame"),
		style=layout_style(.Column, width=200, height=frame_height, padding=5))
	ids.content = container_begin(&ui, .Container, key=key_string("floor-content"),
		style=layout_style(.Column, width=-1, height=LAYOUT_SIZE_FIT_CONTENT, padding=3, gap=2))
	ids.first = container_begin(&ui, .Container, key=key_string("floor-first"), style=layout_style(.Column, width=-1, height=child_height))
	container_end(&ui)
	ids.second = container_begin(&ui, .Container, key=key_string("floor-second"), style=layout_style(.Column, width=-1, height=child_height))
	container_end(&ui)
	ids.third = container_begin(&ui, .Container, key=key_string("floor-third"), style=layout_style(.Column, width=-1, height=child_height))
	container_end(&ui)
	container_end(&ui)
	container_end(&ui)
	container_end(&ui)
	end_frame(&ui)
	return ids
}

@(test)
test_height_max_floor_reuse_never_skips_a_binding_clamp :: proc(t: ^testing.T) {
	// Natural content height: 3 x child + 2 gaps + 2 x padding.
	natural :: proc(child: f32) -> f32 { return 3*child+2*2+2*3 }
	Step :: struct { frame, child: f32 }
	// Shrink the frame through the floor, past it (clamped), grow it back,
	// then grow the content beyond a fixed frame and shrink it again.
	steps := [?]Step{
		{240, 30}, // natural 100, frame inner 230: unclamped
		{150, 30}, // inner 140 >= floor 100: reusable
		{110, 30}, // inner 100 == floor: reusable
		{90, 30},  // inner 80 < floor: the clamp must bind
		{60, 30},  // still clamped, different maximum
		{240, 30}, // unclamped again
		{240, 90}, // natural 280 > inner 230: clamped by content growth
		{240, 20}, // natural 70: unclamped after content shrink
	}
	rt := new_runtime(Rect{0, 0, 240, 400})
	defer destroy_runtime(&rt)
	for step, index in steps {
		ids := layout_floor_test_describe(&rt, step.frame, step.child)
		fresh := new_runtime(Rect{0, 0, 240, 400})
		fresh_ids := layout_floor_test_describe(&fresh, step.frame, step.child)
		content := rt.nodes[ids.content]
		inner := step.frame-2*5
		expected := min(natural(step.child), inner)
		testing.expectf(t, ids == fresh_ids && layout_allocation_test_geometry_matches(&rt, &fresh),
			"step %d (frame %.0f, child %.0f) must match a fresh runtime: retained content %.1f, fresh %.1f",
			index, step.frame, step.child, content.bounds.h, fresh.nodes[fresh_ids.content].bounds.h)
		testing.expectf(t, content.bounds.h == expected,
			"step %d (frame %.0f, child %.0f): content height %.1f, expected min(natural %.1f, inner %.1f)",
			index, step.frame, step.child, content.bounds.h, natural(step.child), inner)
		destroy_runtime(&fresh)
	}
}

@(test)
test_height_max_floor_retains_latest_request_constraints :: proc(t: ^testing.T) {
	rt := new_runtime(Rect{0, 0, 240, 400})
	defer destroy_runtime(&rt)
	ids := layout_floor_test_describe(&rt, 240, 30)
	content := rt.nodes[ids.content]
	state := rt.measure_states[ids.content]
	testing.expect(t, state.height_max_floor_valid && state.height_max_floor == layout_unit_extent(100),
		"an unclamped fit-content Column should retain its natural height as the reuse floor")
	wider := state.cache_key.constraints
	wider.height = layout_axis_constraint_normalize(0, 500)
	hits := rt.stats.measure_cache_hits
	result := layout_measure_node(&rt, content, wider)
	state = rt.measure_states[ids.content]
	testing.expect(t, rt.stats.measure_cache_hits == hits+1 && result.size.height == layout_unit_extent(100),
		"a larger bounded height maximum should reuse the clamp-insensitive result")
	testing.expect(t, state.cache_key.constraints == wider,
		"a floor hit should retain the latest request so retained remeasurement replays it")
	tighter := wider
	tighter.height = layout_axis_constraint_normalize(0, 60)
	misses := rt.stats.measure_cache_misses
	result = layout_measure_node(&rt, content, tighter)
	state = rt.measure_states[ids.content]
	testing.expect(t, rt.stats.measure_cache_misses > misses && result.size.height == layout_unit_extent(60),
		"a maximum below the floor must remeasure and clamp")
	testing.expect(t, !state.height_max_floor_valid,
		"a clamped result must fall back to exact constraint matching")
	unbounded := tighter
	unbounded.height = layout_axis_constraint_normalize(0, -1)
	misses = rt.stats.measure_cache_misses
	result = layout_measure_node(&rt, content, unbounded)
	testing.expect(t, rt.stats.measure_cache_misses > misses && result.size.height == layout_unit_extent(100),
		"boundedness changes are never reused across")
}

LAYOUT_FLOOR_TEST_FONT :: #load("../assets/fonts/AtkinsonHyperlegibleNext-Variable.ttf")

layout_floor_deep_describe :: proc(rt: ^Runtime, buffer: ^Text_Field_Buffer, depth: int, mode: Layout_Composition_Test_Mode) -> Node_ID {
	ui, build := begin_frame(rt)
	if !build { return 0 }
	container_begin(&ui, .Root, key=key_string("floor-deep-root"), style=layout_style(.Column, width=-1, height=800))
	container_begin(&ui, .Container, key=key_string("floor-deep-boundary"),
		style=layout_style(.Column, width=-1, height=LAYOUT_SIZE_FIT_CONTENT, padding=4, gap=2))
	for level in 0..<depth {
		direction := layout_composition_test_direction(mode, depth, level)
		parent_direction := Layout_Direction.Column
		if level > 0 { parent_direction = layout_composition_test_direction(mode, depth, level-1) }
		grow: f32 = 0
		if parent_direction == .Row { grow = 1 }
		container_begin(&ui, .Container, key=key_pair(u64(level+1), 0xF100),
			style=layout_style(direction, width=-1, height=-1, grow=grow, padding=1, gap=1))
	}
	field_grow: f32 = 0
	if layout_composition_test_direction(mode, depth, depth-1) == .Row { field_grow = 1 }
	field := text_field_controlled(&ui, buffer, key=key_string("floor-deep-field"),
		style=layout_style(.Row, grow=field_grow, min_width=32), text_style=Text_Style{overflow=.Wrap})
	for reverse in 0..<depth {
		level := depth-1-reverse
		width := f32(14)
		if layout_composition_test_direction(mode, depth, level) == .Column { width = -1 }
		container_begin(&ui, .Container, key=key_pair(u64(level+1), 0x51DE), style=layout_style(.Column, width=width, height=10))
		container_end(&ui)
		container_end(&ui)
	}
	container_end(&ui)
	container_end(&ui)
	end_frame(&ui)
	return field.node
}

@(test)
test_deep_fit_content_edit_and_resize_match_fresh_runtime :: proc(t: ^testing.T) {
	EDIT :: " This committed edit grows the wrapped note so natural height propagates through every nested level."
	for mode in Layout_Composition_Test_Mode {
		rt := new_runtime(Rect{0, 0, 720, 800})
		rt.root_text_scale = 1.35
		_ = text_engine_load_font(&rt.text_engine, LAYOUT_FLOOR_TEST_FONT)
		buffer, _ := text_field_buffer_init("Compact note", rt.persistent_allocator)
		field := layout_floor_deep_describe(&rt, &buffer, 12, mode)
		testing.expect(t, focus(&rt, field) && set_text_caret(&rt, field, len(buffer.text)), "deep fixture should focus its field")
		change := process_text_edit(&rt, field, Text_Edit{.Insert, EDIT})
		testing.expect(t, change.changed, "deep fixture edit should apply")
		text_change_destroy(&rt, &change)
		testing.expect(t, layout_floor_deep_describe(&rt, &buffer, 12, mode) == field, "edit should keep the field identity")

		for width in ([?]f32{520, 260, 720}) {
			rt.viewport = Rect{0, 0, width, 800}
			invalidate_root(&rt, "deep fixture width change")
			testing.expect(t, layout_floor_deep_describe(&rt, &buffer, 12, mode) == field, "resize should keep the field identity")

			fresh := new_runtime(Rect{0, 0, width, 800})
			fresh.root_text_scale = 1.35
			_ = text_engine_load_font(&fresh.text_engine, LAYOUT_FLOOR_TEST_FONT)
			fresh_buffer, _ := text_field_buffer_init(string(buffer.text[:]), fresh.persistent_allocator)
			_ = layout_floor_deep_describe(&fresh, &fresh_buffer, 12, mode)
			testing.expectf(t, layout_composition_test_geometry_matches(&rt, &fresh),
				"%v deep fit-content tree after edit and resize to %.0f should match a fresh runtime", mode, width)
			text_field_buffer_destroy(&fresh_buffer)
			destroy_runtime(&fresh)
		}
		text_field_buffer_destroy(&buffer)
		destroy_runtime(&rt)
	}
}
