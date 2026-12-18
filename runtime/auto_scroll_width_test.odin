#+build !js
package alicorn

import "core:testing"

auto_width_frame :: proc(rt: ^Runtime, width: f32, automatic := true) -> Node_ID {
	invalidate_root(rt, "horizontal extent")
	ctx, _ := begin_frame(rt)
	container_begin(&ctx, .Root, key="root", style=layout_style(.Column))
	view := scroll_region_begin(&ctx, axes=.Horizontal, content_width_auto=automatic,
		style=layout_style(.Row, height=80, padding=5, gap=7, clip=true), focusable=true)
	if view.id != 0 {
		container_begin(&ctx, .Container, key="group", style=layout_style(.Row, padding=2))
		container_begin(&ctx, .Container, key="item", style=layout_style(width=width, height=20))
		container_end(&ctx)
		container_end(&ctx)
		container_begin(&ctx, .Container, key="grow", style=layout_style(width=60, height=20, grow=1))
		container_end(&ctx)
		scroll_region_end(&ctx)
	}
	container_end(&ctx)
	end_frame(&ctx)
	return view.id
}

@(test)
test_horizontal_extent_tracks_nested_width_and_clamps :: proc(t: ^testing.T) {
	rt := new_runtime(Rect{0,0,160,100})
	defer destroy_runtime(&rt)
	id := auto_width_frame(&rt, 140)
	state := scroll_region_state(&rt, id)
	testing.expect_value(t, state.content_width, f32(211))
	testing.expect_value(t, state.viewport_width, f32(150))
	testing.expect_value(t, state.max_scroll_x, f32(61))
	testing.expect(t, state.horizontal_bar_visible && !state.vertical_bar_visible)
	testing.expect(t, focus(&rt, id) && focused_scroll_region_key(&rt, .End))
	testing.expect_value(t, auto_width_frame(&rt, 140), id)
	grow, _ := node_by_key(&rt, "grow", .Container)
	testing.expect_value(t, rt.nodes[grow].bounds.x, f32(95))
	testing.expect_value(t, rt.nodes[grow].bounds.w, f32(60))
	_ = auto_width_frame(&rt, 190)
	testing.expect_value(t, scroll_region_offset_x(&rt, id), f32(61))
	_ = auto_width_frame(&rt, 100)
	testing.expect_value(t, scroll_region_offset_x(&rt, id), f32(21))
	_ = auto_width_frame(&rt, 20)
	testing.expect_value(t, scroll_region_offset_x(&rt, id), f32(0))
	testing.expect_value(t, rt.nodes[grow].bounds.w, f32(119))
	testing.expect(t, !scroll_region_state(&rt, id).horizontal_bar_visible)
	_ = auto_width_frame(&rt, 190, false)
	testing.expect_value(t, scroll_region_state(&rt, id).content_width, f32(0))
}

@(test)
test_horizontal_extent_text_wrap_cache_and_resize :: proc(t: ^testing.T) {
	describe := proc(rt: ^Runtime, value: string, limit: f32, axes: Scroll_Axes) -> (Node_ID, Node_ID) {
		invalidate_root(rt, "text extent")
		ctx, _ := begin_frame(rt)
		container_begin(&ctx, .Root, key="root", style=layout_style(.Column))
		view := scroll_region_begin(&ctx, axes=axes, content_width_auto=true, content_height_auto=axes == .Both,
			style=layout_style(.Row, height=100, clip=true))
		label := text(&ctx, value, style=layout_style(max_width=limit), text_style={overflow=.Wrap})
		scroll_region_end(&ctx)
		container_end(&ctx)
		end_frame(&ctx)
		return view.id, label
	}
	for axes in ([]Scroll_Axes{.Horizontal, .Both}) {
		rt := new_runtime(Rect{0,0,120,120})
		defer destroy_runtime(&rt)
		_ = text_engine_load_font(&rt.text_engine, FIT_STRETCH_WIDTH_FONT)
		value := "Long text should keep its natural width until the author caps it."
		id, label := describe(&rt, value, -1, axes)
		natural := scroll_region_state(&rt, id)
		testing.expect(t, natural.content_width > 120 && len(rt.nodes[label].text_run.lines) == 1)
		_, _ = describe(&rt, value, -1, axes)
		_, _ = describe(&rt, value, -1, axes)
		measure := rt.stats.measure_nodes_executed
		shape := rt.stats.text_shape_requests
		_, _ = describe(&rt, value, -1, axes)
		testing.expect_value(t, rt.stats.measure_nodes_executed, measure)
		testing.expect_value(t, rt.stats.text_shape_requests, shape)
		_ = scroll_region_set_offset_x(&rt, id, 20)
		rt.viewport.w = natural.content_width+10
		_, _ = describe(&rt, value, -1, axes)
		testing.expect_value(t, scroll_region_offset_x(&rt, id), f32(0))
		rt.viewport.w = 120
		_, _ = describe(&rt, value, 90, axes)
		testing.expect(t, len(rt.nodes[label].text_run.lines) > 1 && scroll_region_state(&rt, id).content_width <= 90)
		_, _ = describe(&rt, value, -1, axes)
		testing.expect_value(t, scroll_region_state(&rt, id).content_width, natural.content_width)
		_, _ = describe(&rt, "Hi", -1, axes)
		testing.expect(t, scroll_region_state(&rt, id).content_width < 120)
	}
}

@(test)
test_horizontal_column_uses_widest_child_and_rejects_conflicting_extents :: proc(t: ^testing.T) {
	rt := new_runtime(Rect{0,0,120,160})
	defer destroy_runtime(&rt)
	ctx, _ := begin_frame(&rt)
	container_begin(&ctx, .Root, key="root", style=layout_style(.Column))
	view := scroll_region_begin(&ctx, axes=.Horizontal, content_width_auto=true,
		style=layout_style(.Column, height=140, padding=4, gap=8, clip=true))
	container_begin(&ctx, .Container, key="wide", style=layout_style(width=215, height=20))
	container_end(&ctx)
	fill := container_begin(&ctx, .Container, key="fill", style=layout_style(height=20))
	container_end(&ctx)
	scroll_region_end(&ctx)
	container_end(&ctx)
	end_frame(&ctx)
	testing.expect_value(t, scroll_region_state(&rt, view.id).content_width, f32(215))
	testing.expect_value(t, rt.nodes[fill].bounds.w, f32(215))
	testing.expect_value(t, rt.nodes[fill].clip.w, f32(112))

	invalidate_root(&rt, "invalid extent")
	ctx, _ = begin_frame(&rt)
	container_begin(&ctx, .Root, key="root", style=layout_style(.Column))
	bad := scroll_region_begin(&ctx, axes=.Horizontal, content_width_auto=true, content_width=123)
	container_end(&ctx)
	end_frame(&ctx)
	testing.expect(t, bad.id == 0 && rt.hard_error)
}
