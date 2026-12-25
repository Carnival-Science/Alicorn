package testui

// A virtual list that is told its current row keeps it in view. No list here
// saves its node or asks to scroll.

import "core:fmt"
import "core:strings"
import "core:testing"
import alicorn "alicorn:runtime"
import ui "alicorn:ui"

@(private="file")
Finder :: struct {
	query:    ui.Text_Buffer,
	selected: int,
	count:    int, // rows that match, whatever the query says
	plain:    bool, // the list is not told its current row
	restore:  alicorn.Scroll_Restore_Request,
	noise:    int,
	list:     alicorn.Node_ID,
}

@(private="file")
finder_render :: proc(app: ^Finder, ctx: ^ui.UI) {
	if ui.column(ctx, padding=0, gap=0, grow=1, height=-1) {
		if field := ui.text_field(ctx, "Find", &app.query); field.changed { app.selected = 0 }
		if ui.button(ctx, "Noise") { app.noise += 1 }
		ui.text(ctx, fmt.tprintf("Noise %d", app.noise))
		current := ui.current_row(app.selected, app.query.text)
		if app.plain { current = {} }
		if list, ok := ui.virtual_list(ctx, app.count, 30, key="rows", current=current, restore=app.restore); ok {
			app.list = list.scroll.id
			for row in list.first..<list.last {
				name := fmt.tprintf("Row %d", row)
				_ = ui.button(ctx, name, key=name, height=30)
			}
		}
	}
}

@(private="file")
finder_open :: proc(t: ^testing.T, app: ^Finder, height := 400) -> (h: Test_Handle(Finder), ok: bool) {
	if app.count == 0 { app.count = 100 }
	app.query, _ = ui.text_buffer("")
	status: Status
	h, status = open(app, ui.Program(Finder){render=finder_render}, width=400, height=height)
	return h, testing.expect_value(t, status, Status.Ok)
}

@(private="file")
finder_close :: proc(h: ^Test_Handle(Finder), app: ^Finder) {
	close(h)
	ui.text_buffer_destroy(&app.query)
}

@(private="file")
finder_expect_shown :: proc(t: ^testing.T, h: ^Test_Handle(Finder), app: ^Finder, row: int, shown: bool, when_: string, loc := #caller_location) {
	list := alicorn.scroll_region_state(h.runtime, app.list)
	top := f32(row)*30
	in_view := top >= list.offset_y-0.5 && top+30 <= list.offset_y+list.viewport_height+0.5
	testing.expectf(t, in_view == shown, "%s: row %d in view: %v, wanted %v (offset %.0f, viewport %.0f)",
		when_, row, in_view, shown, list.offset_y, list.viewport_height, loc=loc)
	found := find(h, Query{role=.Button, name=fmt.tprintf("Row %d", row), match_role=true, match_name=true})
	defer destroy_find_result(&found)
	if shown { testing.expectf(t, found.match == .Unique, "%s: row %d should be described", when_, row, loc=loc) }
}

@(private="file")
finder_scroll :: proc(h: ^Test_Handle(Finder), app: ^Finder, offset: f32) {
	_ = alicorn.scroll_region_set_offset(h.runtime, app.list, offset, "as the wheel would")
	_ = refresh(h)
}

@(test)
test_a_list_shows_its_current_row_when_it_changes_and_lets_the_person_scroll_away :: proc(t: ^testing.T) {
	app := Finder{selected=70}
	h, ok := finder_open(t, &app)
	defer finder_close(&h, &app)
	if !ok { return }
	finder_expect_shown(t, &h, &app, 70, true, "opened at row 70")
	for row in ([]int{71, 90, 99, 40, 0}) {
		app.selected = row
		_ = refresh(&h)
		finder_expect_shown(t, &h, &app, row, true, "the current row moved")
	}
	finder_scroll(&h, &app, 1500)
	finder_expect_shown(t, &h, &app, 0, false, "scrolled away")
	testing.expect_value(t, click_name(&h, "Noise"), Status.Ok)
	finder_expect_shown(t, &h, &app, 0, false, "something else changed")
	testing.expect_value(t, alicorn.scroll_region_offset(h.runtime, app.list), f32(1500))
}

// The bug this exists for: the highlight returns to the first match, and the
// list was still showing where the last one was.
@(test)
test_a_new_search_brings_the_current_row_back_into_view :: proc(t: ^testing.T) {
	for plain in ([]bool{false, true}) {
		app := Finder{plain=plain}
		h, ok := finder_open(t, &app)
		defer finder_close(&h, &app)
		if !ok { return }
		testing.expect_value(t, click_name(&h, "Find"), Status.Ok)
		finder_scroll(&h, &app, 1500)
		testing.expect_value(t, type_text(&h, "r"), Status.Ok)
		testing.expect(t, strings.compare(app.query.text, "r") == 0)
		finder_expect_shown(t, &h, &app, 0, !plain, "typed with the same row current")
	}
}

@(test)
test_a_resized_list_follows_only_a_row_that_was_in_view :: proc(t: ^testing.T) {
	app := Finder{selected=50}
	h, ok := finder_open(t, &app)
	defer finder_close(&h, &app)
	if !ok { return }
	for height in ([]int{220, 600, 180}) {
		testing.expect_value(t, resize(&h, 400, height), Status.Ok)
		finder_expect_shown(t, &h, &app, 50, true, "resized with the row in view")
	}
	finder_scroll(&h, &app, 0)
	testing.expect_value(t, resize(&h, 400, 300), Status.Ok)
	finder_expect_shown(t, &h, &app, 50, false, "resized after scrolling away")
}

@(test)
test_a_row_that_arrives_later_is_shown_when_it_does :: proc(t: ^testing.T) {
	app := Finder{selected=60, count=3}
	h, ok := finder_open(t, &app)
	defer finder_close(&h, &app)
	if !ok { return }
	app.count = 100
	_ = refresh(&h)
	finder_expect_shown(t, &h, &app, 60, true, "the rows arrived")
	app.selected = -1
	_ = refresh(&h)
	finder_expect_shown(t, &h, &app, 60, true, "no current row leaves the list alone")
}

@(test)
test_a_saved_position_wins_over_the_row_a_list_opens_with :: proc(t: ^testing.T) {
	app := Finder{selected=5, restore={token=1, offset_y=1200}}
	h, ok := finder_open(t, &app)
	defer finder_close(&h, &app)
	if !ok { return }
	testing.expect_value(t, alicorn.scroll_region_offset(h.runtime, app.list), f32(1200))
	app.selected = 6
	_ = refresh(&h)
	finder_expect_shown(t, &h, &app, 6, true, "the row moved after the position was restored")
}
