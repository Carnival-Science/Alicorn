#+build !js

package alicorn

import "core:testing"

SCROLL_CONTENT_TEST_ROWS :: 12
SCROLL_CONTENT_TEST_ROW_HEIGHT :: f32(40)
SCROLL_CONTENT_TEST_PADDING :: f32(5)
SCROLL_CONTENT_TEST_GAP :: f32(4)

scroll_content_test_natural_height :: proc() -> f32 {
	rows := f32(SCROLL_CONTENT_TEST_ROWS)
	return rows*SCROLL_CONTENT_TEST_ROW_HEIGHT+(rows-1)*SCROLL_CONTENT_TEST_GAP+2*SCROLL_CONTENT_TEST_PADDING
}

// The content node is what ui.scroll_content describes: a .Virtual_List that
// follows an offset the application reads from its region.
scroll_content_test_describe :: proc(rt: ^Runtime, content_height, content_grow: f32) -> (region, content, first_row: Node_ID) {
	invalidate_root(rt, "scroll_content in an auto-height scroll region")
	ui, build := begin_frame(rt)
	if !build { return }
	container_begin(&ui, .Root, key="scroll-content-root", style=layout_style(.Column, width=320, height=140))
	handle := scroll_region_begin(&ui, key="scroll-content-region", content_height_auto=true,
		style=layout_style(.Column, grow=1, clip=true), axes=.Vertical, scrollbars=.Hidden)
	region = handle.id
	content = container_begin(&ui, .Virtual_List, key="scroll-content",
		style=layout_style(.Column, height=content_height, grow=content_grow,
			padding=SCROLL_CONTENT_TEST_PADDING, gap=SCROLL_CONTENT_TEST_GAP, clip=true),
		scroll_offset_y=handle.offset_y)
	for i in 0..<SCROLL_CONTENT_TEST_ROWS {
		row := container_begin(&ui, .Container, key=key_u64(u64(i+1)),
			style=layout_style(height=SCROLL_CONTENT_TEST_ROW_HEIGHT))
		if i == 0 { first_row = row }
		container_end(&ui)
	}
	container_end(&ui)
	scroll_region_end(&ui)
	container_end(&ui)
	end_frame(&ui)
	return
}

scroll_content_test_expect_measured :: proc(t: ^testing.T, content_height, content_grow: f32) {
	rt := new_runtime({0, 0, 320, 140})
	defer destroy_runtime(&rt)
	region_id, content_id, row_id := scroll_content_test_describe(&rt, content_height, content_grow)

	expected := scroll_content_test_natural_height()
	testing.expectf(t, rt.nodes[region_id].scroll_content_height == expected,
		"the auto extent should cover the content's rows: %.1f, want %.1f",
		rt.nodes[region_id].scroll_content_height, expected)
	testing.expectf(t, rt.nodes[row_id].bounds.h == SCROLL_CONTENT_TEST_ROW_HEIGHT,
		"rows must not be squeezed: %.1f", rt.nodes[row_id].bounds.h)
	before := rt.nodes[row_id].bounds.y

	testing.expect(t, scroll_region_set_offset(&rt, region_id, 100))
	_, content_id, row_id = scroll_content_test_describe(&rt, content_height, content_grow)
	testing.expectf(t, rt.nodes[row_id].bounds.y == before-100,
		"rows should follow the region's offset: moved %.1f", before-rt.nodes[row_id].bounds.y)
	testing.expect(t, rt.nodes[content_id].bounds.y == rt.nodes[region_id].bounds.y,
		"the content itself stays at the viewport's top; only what it holds moves")
}

@(test)
test_auto_scroll_region_measures_fit_content_scroll_content :: proc(t: ^testing.T) {
	scroll_content_test_expect_measured(t, LAYOUT_SIZE_FIT_CONTENT, 0)
}

@(test)
test_auto_scroll_region_measures_auto_height_scroll_content :: proc(t: ^testing.T) {
	scroll_content_test_expect_measured(t, -1, 1)
}

@(test)
test_fit_content_scroll_content_measures_outside_a_scroll_region :: proc(t: ^testing.T) {
	rt := new_runtime({0, 0, 320, 400})
	defer destroy_runtime(&rt)
	invalidate_root(&rt, "fit-content scroll_content")
	ui, _ := begin_frame(&rt)
	container_begin(&ui, .Root, key="root", style=layout_style(.Row, width=320, height=400, align=.Start))
	content := container_begin(&ui, .Virtual_List, key="content",
		style=layout_style(.Column, width=LAYOUT_SIZE_FIT_CONTENT, height=LAYOUT_SIZE_FIT_CONTENT, padding=5, gap=4))
	for i in 0..<3 {
		container_begin(&ui, .Container, key=key_u64(u64(i+1)), style=layout_style(width=120, height=20))
		container_end(&ui)
	}
	container_end(&ui)
	container_end(&ui)
	end_frame(&ui)
	testing.expectf(t, rt.nodes[content].bounds.w == 130 && rt.nodes[content].bounds.h == 78,
		"content should fit its rows: %.1f x %.1f", rt.nodes[content].bounds.w, rt.nodes[content].bounds.h)
}

// A virtual list's row viewport shares the node kind. It states its height and
// keeps its viewport size, even under an auto-height region.
@(test)
test_virtual_list_viewport_is_not_measured_from_realized_rows :: proc(t: ^testing.T) {
	rt := new_runtime({0, 0, 320, 400})
	defer destroy_runtime(&rt)
	describe :: proc(rt: ^Runtime) -> (outer: Node_ID, list: Virtual_List_Handle) {
		invalidate_root(rt, "virtual list under an auto region")
		ui, _ := begin_frame(rt)
		container_begin(&ui, .Root, key="root", style=layout_style(.Column, width=320, height=400))
		region := scroll_region_begin(&ui, key="outer", content_height_auto=true,
			style=layout_style(.Column, grow=1, clip=true), axes=.Vertical, scrollbars=.Hidden)
		outer = region.id
		list = virtual_list_begin(&ui, 1000, 24, key="list", style=layout_style(height=96), scrollbars=.Hidden)
		for i in list.first..<list.last {
			container_begin(&ui, .Container, key=key_u64(u64(i+1)), style=layout_style(height=24))
			container_end(&ui)
		}
		virtual_list_end(&ui, list)
		scroll_region_end(&ui)
		container_end(&ui)
		end_frame(&ui)
		return
	}
	_, _ = describe(&rt)
	outer, list := describe(&rt)
	testing.expect(t, rt.nodes[list.content].bounds.h == 96, "the row viewport keeps the list's height")
	testing.expect(t, rt.nodes[list.scroll.id].scroll_content_height == 24000, "the extent comes from the item count")
	testing.expect(t, rt.nodes[outer].scroll_content_height == 96, "the outer region counts the list's own height")
}
