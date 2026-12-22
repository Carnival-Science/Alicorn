package testui

import "core:fmt"
import "core:testing"
import alicorn "alicorn:runtime"
import ui "alicorn:ui"

Select_Scroll_App :: struct { selected: u64, options: [40]alicorn.Select_Option }

@(private="file")
select_scroll_render :: proc(app: ^Select_Scroll_App, ctx: ^ui.UI) {
	result := alicorn.select_control(ctx, alicorn.key_string("long"), "Long", app.options[:], app.selected)
	if result.changed { app.selected = result.selected_key }
}

// A Select longer than its popup must keep the active option in view on every
// description, not only on the one that scrolled to it.
@(test)
test_select_keeps_the_active_option_in_view_when_described_again :: proc(t: ^testing.T) {
	app := Select_Scroll_App{selected=1}
	for &option, index in app.options {
		option = {key=u64(index+1), label=fmt.tprintf("%c%02d option", 'a'+rune(index/10), index)}
	}
	h, status := open(&app, select_scroll_render, width=300, height=260)
	defer close(&h)
	if !testing.expect_value(t, status, Status.Ok) { return }
	trigger := find(&h, Query{name="Long", match_name=true})
	defer destroy_find_result(&trigger)
	if !testing.expect_value(t, click(&h, &trigger.element), Status.Ok) { return }

	expect_in_view :: proc(t: ^testing.T, h: ^Test_Handle(Select_Scroll_App), when_: string) {
		rt := h.runtime
		row := alicorn.layout_node_finalized_geometry(rt, alicorn.focused_node(rt)).bounds
		list := alicorn.layout_node_finalized_geometry(rt, rt.select.scroll_node).bounds
		testing.expectf(t, row.y >= list.y-1 && row.y+row.h <= list.y+list.h+1,
			"%s: the active option %v must lie inside the list %v (scroll %v)", when_, row, list, rt.nodes[rt.select.scroll_node].scroll_offset_y)
	}
	testing.expect_value(t, step(&h, Input{kind=.Text_Commit, text="c"}), Status.Ok)
	expect_in_view(t, &h, "after typing")
	testing.expect_value(t, refresh(&h), Status.Ok)
	expect_in_view(t, &h, "after an unrelated update")
	testing.expect_value(t, step(&h, Input{kind=.Key, key=.Down}), Status.Ok)
	expect_in_view(t, &h, "after Down")
	testing.expect_value(t, step(&h, Input{kind=.Key, key=.End}), Status.Ok)
	expect_in_view(t, &h, "after End")
	testing.expect_value(t, refresh(&h), Status.Ok)
	expect_in_view(t, &h, "after End and an unrelated update")
}
