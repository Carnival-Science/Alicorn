#+build !js
package alicorn

import "core:testing"

SEMANTIC_SCROLL_BUTTON_COUNT :: 10
SEMANTIC_SCROLL_BUTTON_HEIGHT :: f32(40)

Semantic_Scroll_Fixture :: struct {
	described: bool,
	content_height: f32,
	region, inner_region: Node_ID,
	buttons: [SEMANTIC_SCROLL_BUTTON_COUNT]Node_ID,
	inner_button: Node_ID,
	outside: Node_ID,
}

semantic_scroll_fixture_button :: proc(ui: ^UI, label: string, key: UI_Key, style: Layout_Style) -> Node_ID {
	id, _ := button_begin(ui, label, key, style=style)
	button_end(ui)
	return id
}

// A 100-pixel region holds ten 40-pixel buttons. The last row can hold a
// nested region instead.
semantic_scroll_fixture_render :: proc(rt: ^Runtime, state: ^Semantic_Scroll_Fixture, nested := false) {
	invalidate_root(rt, "semantic scroll fixture")
	ui, build := begin_frame(rt)
	if !build { return }
	container_begin(&ui, .Root, key=key_string("root"), style=layout_style(.Column))
	state.outside = semantic_scroll_fixture_button(&ui, "Outside", key_string("outside"), layout_style(width=100, height=20))
	region := scroll_region_begin(&ui, key=key_string("region"), viewport_height=100, viewport_width=200,
		content_height=state.content_height, line_height=20, axes=.Vertical, focusable=true,
		style=layout_style(.Column, width=200, height=100))
	state.region = region.id
	if state.described { _ = semantic_description(&ui, .Scroll_View, "Log") }
	for index in 0..<SEMANTIC_SCROLL_BUTTON_COUNT {
		if nested && index == SEMANTIC_SCROLL_BUTTON_COUNT-1 {
			inner := scroll_region_begin(&ui, key=key_string("inner"), viewport_height=40, viewport_width=100,
				content_width=300, content_height=40, axes=.Horizontal,
				style=layout_style(.Row, width=100, height=SEMANTIC_SCROLL_BUTTON_HEIGHT))
			state.inner_region = inner.id
			container_begin(&ui, .Container, key=key_string("spacer"), style=layout_style(width=200, height=20))
			container_end(&ui)
			state.inner_button = semantic_scroll_fixture_button(&ui, "Inner", key_string("inner-button"), layout_style(width=100, height=20))
			scroll_region_end(&ui)
			continue
		}
		state.buttons[index] = semantic_scroll_fixture_button(&ui, "Row", key_u64(u64(index+1)), layout_style(width=100, height=SEMANTIC_SCROLL_BUTTON_HEIGHT))
	}
	scroll_region_end(&ui)
	container_end(&ui)
	end_frame(&ui)
}

semantic_scroll_fixture_node :: proc(rt: ^Runtime, id: Node_ID) -> Semantic_Node {
	return rt.semantic_entities[semantic_visual_id(id)].node
}

@(test)
test_semantic_scroll_view_publishes_position_and_range :: proc(t: ^testing.T) {
	rt := new_runtime(Rect{0, 0, 320, 240})
	defer destroy_runtime(&rt)
	state := Semantic_Scroll_Fixture{described=true, content_height=400}
	semantic_scroll_fixture_render(&rt, &state)
	node := semantic_scroll_fixture_node(&rt, state.region)
	testing.expect_value(t, node.scroll, Semantic_Scroll{y=0, y_max=300, has_y=true})
	testing.expect(t, semantic_actions_has(node.actions, .Scroll_Forward) && semantic_actions_has(node.actions, .Scroll_Backward) &&
		semantic_actions_has(node.actions, .Focus), "the runtime advertises what it performs")

	revision := semantic_revision(&rt)
	testing.expect(t, scroll_region_set_offset(&rt, state.region, 120))
	semantic_scroll_fixture_render(&rt, &state)
	testing.expect_value(t, semantic_scroll_fixture_node(&rt, state.region).scroll.y, 120)
	testing.expect(t, semantic_revision(&rt) != revision, "a scroll must reach revision-based hosts")

	// Shrinking content clamps the position and the range together.
	state.content_height = 150
	semantic_scroll_fixture_render(&rt, &state)
	testing.expect_value(t, semantic_scroll_fixture_node(&rt, state.region).scroll, Semantic_Scroll{y=50, y_max=50, has_y=true})
	state.content_height = 80
	semantic_scroll_fixture_render(&rt, &state)
	testing.expect_value(t, semantic_scroll_fixture_node(&rt, state.region).scroll, Semantic_Scroll{})
}

@(test)
test_semantic_scroll_view_offers_paging_only_while_content_overflows :: proc(t: ^testing.T) {
	rt := new_runtime(Rect{0, 0, 320, 240})
	defer destroy_runtime(&rt)
	state := Semantic_Scroll_Fixture{described=true}
	PAGING :: Semantic_Actions{.Scroll_Forward, .Scroll_Backward}
	// Each extent is rendered twice so the unchanged-node path is covered too.
	for content_height in ([?]f32{80, 80, 400, 400, 80, 80}) {
		state.content_height = content_height
		semantic_scroll_fixture_render(&rt, &state)
		node := semantic_scroll_fixture_node(&rt, state.region)
		overflows := content_height > 100
		testing.expect_value(t, node.actions & PAGING, PAGING if overflows else Semantic_Actions{})
		testing.expect(t, semantic_actions_has(node.actions, .Focus), "paging must not affect other actions")
		testing.expect(t, semantic_action_request(&rt, node.id, .Scroll_Backward) == overflows,
			"a region that cannot scroll must refuse the request")
	}
}

@(test)
test_semantic_scroll_view_pages_a_horizontal_region :: proc(t: ^testing.T) {
	rt := new_runtime(Rect{0, 0, 320, 240})
	defer destroy_runtime(&rt)
	render :: proc(rt: ^Runtime) -> Node_ID {
		invalidate_root(rt, "horizontal scroll fixture")
		ui, build := begin_frame(rt)
		if !build { return 0 }
		container_begin(&ui, .Root, key=key_string("root"), style=layout_style(.Column))
		region := scroll_region_begin(&ui, key=key_string("strip"), viewport_height=40, viewport_width=100,
			content_width=250, content_height=40, axes=.Horizontal, style=layout_style(.Row, width=100, height=40))
		_ = semantic_description(&ui, .Scroll_View, "Strip")
		scroll_region_end(&ui)
		container_end(&ui)
		end_frame(&ui)
		return region.id
	}
	region := render(&rt)
	id := semantic_visual_id(region)
	scroll := rt.semantic_entities[id].node.scroll
	testing.expect(t, scroll.has_x && !scroll.has_y && scroll.x_max == 150)
	for expected in ([?]f32{100, 150}) {
		testing.expect(t, semantic_action_request(&rt, id, .Scroll_Forward))
		_ = render(&rt)
		testing.expect_value(t, scroll_region_offset_x(&rt, region), expected)
	}
	testing.expect(t, semantic_action_request(&rt, id, .Scroll_Backward))
	testing.expect_value(t, scroll_region_offset_x(&rt, region), 50)
}

@(test)
test_semantic_scroll_view_pages_without_application_code :: proc(t: ^testing.T) {
	rt := new_runtime(Rect{0, 0, 320, 240})
	defer destroy_runtime(&rt)
	state := Semantic_Scroll_Fixture{described=true, content_height=400}
	semantic_scroll_fixture_render(&rt, &state)
	id := semantic_visual_id(state.region)
	offsets := [?]f32{100, 200, 300, 300}
	for expected in offsets {
		testing.expect(t, semantic_action_request(&rt, id, .Scroll_Forward))
		semantic_scroll_fixture_render(&rt, &state)
		testing.expect_value(t, scroll_region_offset(&rt, state.region), expected)
	}
	testing.expect(t, semantic_action_request(&rt, id, .Scroll_Backward))
	testing.expect_value(t, scroll_region_offset(&rt, state.region), 200)
	_, queued := semantic_request_pop(&rt)
	testing.expect(t, !queued, "a runtime-owned scroll must not also reach the application")
}

@(test)
test_semantic_reveal_scrolls_controls_inside_a_scroll_view :: proc(t: ^testing.T) {
	rt := new_runtime(Rect{0, 0, 320, 240})
	defer destroy_runtime(&rt)
	state := Semantic_Scroll_Fixture{described=true, content_height=400}
	semantic_scroll_fixture_render(&rt, &state)
	testing.expect(t, semantic_actions_has(semantic_scroll_fixture_node(&rt, state.buttons[7]).actions, .Scroll_Into_View) &&
		!semantic_actions_has(semantic_scroll_fixture_node(&rt, state.outside).actions, .Scroll_Into_View),
		"only controls inside the Scroll_View advertise Scroll_Into_View")

	// Row 7 spans 280..320, so its bottom edge aligns at offset 220.
	testing.expect(t, semantic_reveal_request(&rt, semantic_visual_id(state.buttons[7])))
	testing.expect_value(t, scroll_region_offset(&rt, state.region), 220)
	// A second request before layout still measures from the published layout.
	testing.expect(t, semantic_reveal_request(&rt, semantic_visual_id(state.buttons[5])))
	testing.expect_value(t, scroll_region_offset(&rt, state.region), 140)
	semantic_scroll_fixture_render(&rt, &state)

	wakes := rt.stats.accessibility_reveal_wakes
	testing.expect(t, semantic_reveal_request(&rt, semantic_visual_id(state.buttons[4])))
	testing.expect(t, scroll_region_offset(&rt, state.region) == 140 && rt.stats.accessibility_reveal_wakes == wakes,
		"revealing a visible control must not scroll or wake")
	testing.expect(t, semantic_reveal_request(&rt, semantic_visual_id(state.buttons[1])))
	testing.expect_value(t, scroll_region_offset(&rt, state.region), 40)
	testing.expect(t, !semantic_reveal_request(&rt, semantic_visual_id(state.outside)),
		"a control outside every region has nothing to scroll")
}

@(test)
test_semantic_reveal_scrolls_nested_regions :: proc(t: ^testing.T) {
	rt := new_runtime(Rect{0, 0, 320, 240})
	defer destroy_runtime(&rt)
	state := Semantic_Scroll_Fixture{described=true, content_height=400}
	semantic_scroll_fixture_render(&rt, &state, nested=true)
	testing.expect(t, semantic_reveal_request(&rt, semantic_visual_id(state.inner_button)))
	semantic_scroll_fixture_render(&rt, &state, nested=true)
	testing.expect_value(t, scroll_region_offset_x(&rt, state.inner_region), 200)
	button := rt.nodes[state.inner_button]
	viewport := scroll_region_state(&rt, state.region).viewport_bounds
	testing.expect(t, button.bounds.y >= viewport.y && button.bounds.y+button.bounds.h <= viewport.y+viewport.h,
		"both regions must move so the inner control is visible")
}

@(test)
test_semantic_scroll_role_change_updates_unchanged_descendants :: proc(t: ^testing.T) {
	rt := new_runtime(Rect{0, 0, 320, 240})
	defer destroy_runtime(&rt)
	state := Semantic_Scroll_Fixture{content_height=400}
	for described in ([?]bool{false, false, true, true, false}) {
		state.described = described
		semantic_scroll_fixture_render(&rt, &state)
		testing.expect_value(t, semantic_actions_has(semantic_scroll_fixture_node(&rt, state.buttons[2]).actions, .Scroll_Into_View), described)
	}
	skipped := rt.stats.semantic_reuse_sync_skipped
	state.described = true
	semantic_scroll_fixture_render(&rt, &state)
	semantic_scroll_fixture_render(&rt, &state)
	semantic_scroll_fixture_render(&rt, &state)
	testing.expect(t, rt.stats.semantic_reuse_sync_skipped > skipped,
		"inherited actions must not disable the unchanged-node fast path")
}
