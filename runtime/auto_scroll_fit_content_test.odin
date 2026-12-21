#+build !js

package alicorn

import "core:testing"

AUTO_SCROLL_FIT_TEST_ROW_HEIGHT :: f32(24)
AUTO_SCROLL_FIT_TEST_INNER_GAP :: f32(2)
AUTO_SCROLL_FIT_TEST_INNER_PADDING :: f32(3)
AUTO_SCROLL_FIT_TEST_OUTER_PADDING :: f32(5)
AUTO_SCROLL_FIT_TEST_TAIL_HEIGHT :: f32(30)

auto_scroll_fit_content_test_describe :: proc(rt: ^Runtime, row_count: int) -> (region, outer, inner, tail: Node_ID) {
	invalidate_root(rt, "nested fit-content auto-scroll fixture")
	ui, build := begin_frame(rt)
	if !build { return }
	container_begin(&ui, .Root, key=key_string("auto-scroll-fit-root"),
		style=layout_style(.Column, width=320, height=rt.viewport.h))
	region_handle := scroll_region_begin(
		&ui,
		key=key_string("auto-scroll-fit-region"),
		content_height_auto=true,
		style=layout_style(.Column, width=-1, height=-1, grow=1, clip=true),
		label="Nested fit-content scroll extent",
		axes=.Vertical,
		scrollbars=.Hidden,
	)
	region = region_handle.id
	outer = container_begin(&ui, .Container, key=key_string("auto-scroll-fit-outer"),
		style=layout_style(.Column, width=-1, height=LAYOUT_SIZE_FIT_CONTENT,
			padding=AUTO_SCROLL_FIT_TEST_OUTER_PADDING))
	inner = container_begin(&ui, .Container, key=key_string("auto-scroll-fit-inner"),
		style=layout_style(.Column, width=-1, height=LAYOUT_SIZE_FIT_CONTENT,
			padding=AUTO_SCROLL_FIT_TEST_INNER_PADDING, gap=AUTO_SCROLL_FIT_TEST_INNER_GAP))
	for index in 0..<row_count {
		container_begin(&ui, .Container, key=key_u64(u64(index+1)),
			style=layout_style(width=-1, height=AUTO_SCROLL_FIT_TEST_ROW_HEIGHT))
		container_end(&ui)
	}
	container_end(&ui)
	container_end(&ui)
	tail = container_begin(&ui, .Container, key=key_string("auto-scroll-fit-tail"),
		style=layout_style(width=-1, height=AUTO_SCROLL_FIT_TEST_TAIL_HEIGHT))
	container_end(&ui)
	scroll_region_end(&ui)
	container_end(&ui)
	end_frame(&ui)
	return
}

auto_scroll_fit_content_test_expected_height :: proc(row_count: int) -> f32 {
	rows := f32(row_count)*AUTO_SCROLL_FIT_TEST_ROW_HEIGHT
	gaps := f32(max(row_count-1, 0))*AUTO_SCROLL_FIT_TEST_INNER_GAP
	inner := rows+gaps+2*AUTO_SCROLL_FIT_TEST_INNER_PADDING
	outer := inner+2*AUTO_SCROLL_FIT_TEST_OUTER_PADDING
	return outer+AUTO_SCROLL_FIT_TEST_TAIL_HEIGHT
}

@(test)
test_auto_scroll_region_measures_nested_fit_content_children_across_growth_and_resize :: proc(t: ^testing.T) {
	rt := new_runtime(Rect{0, 0, 320, 140})
	defer destroy_runtime(&rt)
	row_counts := []int{8, 10, 1}
	view_heights := []f32{140, 90, 90}
	previous_content_height: f32 = 0

	for index in 0..<len(row_counts) {
		if index > 0 {
			rt.viewport.h = view_heights[index]
		}
		region_id, outer_id, inner_id, tail_id := auto_scroll_fit_content_test_describe(&rt, row_counts[index])
		if !testing.expect(t, region_id != 0 && outer_id != 0 && inner_id != 0 && tail_id != 0,
			"the scroll region, nested fit-content wrappers, and trailing sibling should all be retained") { return }

		region := rt.nodes[region_id]
		outer := rt.nodes[outer_id]
		inner := rt.nodes[inner_id]
		tail := rt.nodes[tail_id]
		expected_content_height := auto_scroll_fit_content_test_expected_height(row_counts[index])
		expected_inner_height := expected_content_height-AUTO_SCROLL_FIT_TEST_OUTER_PADDING*2-AUTO_SCROLL_FIT_TEST_TAIL_HEIGHT
		expected_outer_height := expected_content_height-AUTO_SCROLL_FIT_TEST_TAIL_HEIGHT
		viewport_height := view_heights[index]

		if !testing.expectf(t, region.scroll_content_height == expected_content_height &&
			region.scroll_viewport_height == viewport_height,
			"auto scroll extent should measure nested content independently from the %.0fpx viewport: content %.1f",
			viewport_height, region.scroll_content_height) { return }
		if !testing.expect(t, outer.bounds.h == expected_outer_height && inner.bounds.h == expected_inner_height,
			"nested fit-content wrappers should keep their complete measured heights") { return }
		if !testing.expect(t, tail.bounds.y == outer.bounds.y+outer.bounds.h &&
			tail.bounds.y+tail.bounds.h <= region.bounds.y+region.scroll_content_height,
			"the trailing sibling should follow the full wrapper without overlap or extent clipping") { return }
		if index > 0 {
			if row_counts[index] > row_counts[index-1] {
				if !testing.expect(t, region.scroll_content_height > previous_content_height,
					"adding rows should grow the retained auto-scroll extent") { return }
			} else if !testing.expect(t, region.scroll_content_height < previous_content_height,
				"removing rows should shrink the retained auto-scroll extent") { return }
		}
		previous_content_height = region.scroll_content_height
	}
}

@(test)
test_auto_scroll_fit_content_grow_preserves_offset_on_rebuild :: proc(t: ^testing.T) {
	rt := new_runtime({0, 0, 320, 140})
	defer destroy_runtime(&rt)
	describe :: proc(rt: ^Runtime, count: int) -> Node_ID {
		invalidate_root(rt, "fit viewport rebuild")
		ui, _ := begin_frame(rt)
		container_begin(&ui, .Root, key="root", style=layout_style(.Column, width=320, height=140))
		region := scroll_region_begin(&ui, key="scroll", content_height_auto=true,
			style=layout_style(.Column, height=LAYOUT_SIZE_FIT_CONTENT, grow=1, clip=true),
			axes=.Vertical)
		for i in 0..<count {
			container_begin(&ui, .Container, key=key_u64(u64(i+1)), style=layout_style(height=40))
			container_end(&ui)
		}
		scroll_region_end(&ui)
		container_end(&ui)
		end_frame(&ui)
		return region.id
	}
	id := describe(&rt, 12)
	if !testing.expect(t, scroll_region_set_offset(&rt, id, 9999)) { return }
	before := rt.nodes[id].scroll_offset_y
	_ = describe(&rt, 12)
	testing.expect(t, before > 0 && rt.nodes[id].scroll_offset_y == before, "rebuilding must preserve the visible scroll position")
	_ = describe(&rt, 1)
	testing.expect(t, rt.nodes[id].scroll_offset_y == 0, "shrinking content must clamp the offset")
}
