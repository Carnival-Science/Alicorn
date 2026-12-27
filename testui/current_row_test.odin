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
	named:    bool, // the field is told which row is current
	rows:     Finder_Rows,
	no_list:  bool,
}

@(private="file")
Finder_Rows :: enum { Buttons, Wrapped, With_Badge }

@(private="file")
finder_render :: proc(app: ^Finder, ctx: ^ui.UI) {
	if ui.column(ctx, padding=0, gap=0, grow=1, height=-1) {
		field := ui.text_field(ctx, "Find", &app.query)
		if field.changed { app.selected = 0 }
		if ui.button(ctx, "Noise") { app.noise += 1 }
		ui.text(ctx, fmt.tprintf("Noise %d", app.noise))
		current := ui.current_row(app.selected, app.query.text)
		if app.named { current.field = field.node }
		if app.plain { current = {} }
		if app.no_list { return }
		if list, ok := ui.virtual_list(ctx, app.count, 30, key="rows", current=current, restore=app.restore); ok {
			app.list = list.scroll.id
			for row in list.first..<list.last {
				name := fmt.tprintf("Row %d", row)
				switch app.rows {
				case .Buttons:
					_ = ui.button(ctx, name, key=name, height=30)
				case .Wrapped:
					if ui.row(ctx, key=name, height=30, padding=0) { _ = ui.button(ctx, name, key="open", height=30) }
				case .With_Badge:
					if row == list.first { _ = ui.positioned_text(ctx, "New", 0, 0, key="badge") }
					_ = ui.button(ctx, name, key=name, height=30)
				}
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

// What assistive technology is told the field points at, by name.
@(private="file")
finder_expect_named :: proc(t: ^testing.T, h: ^Test_Handle(Finder), name: string, when_: string, loc := #caller_location) {
	field := find(h, Query{role=.Text_Field, name="Find", match_role=true, match_name=true})
	defer destroy_find_result(&field)
	testing.expectf(t, field.match == .Unique, "%s: the field should be described", when_, loc=loc)
	id := field.element.active_descendant_id
	if name == "" {
		testing.expectf(t, id == {}, "%s: the field should name no row", when_, loc=loc)
		return
	}
	row := find(h, Query{role=.Button, name=name, match_role=true, match_name=true})
	defer destroy_find_result(&row)
	testing.expectf(t, row.match == .Unique && id == row.element.semantic_id, "%s: the field should name %q", when_, name, loc=loc)
}

@(test)
test_a_field_names_the_current_row_while_it_keeps_the_keyboard :: proc(t: ^testing.T) {
	for rows in Finder_Rows {
		app := Finder{named=true, rows=rows, selected=70}
		h, ok := finder_open(t, &app)
		defer finder_close(&h, &app)
		if !ok { return }
		finder_expect_named(t, &h, "Row 70", "opened at row 70")
		testing.expect_value(t, click_name(&h, "Find"), Status.Ok)
		app.selected = 71
		_ = refresh(&h)
		finder_expect_named(t, &h, "Row 71", "the current row moved")
		field := find(&h, Query{role=.Text_Field, name="Find", match_role=true, match_name=true})
		testing.expect(t, field.element.focused, "the keyboard stays in the field")
		destroy_find_result(&field)
		testing.expect_value(t, type_text(&h, "r"), Status.Ok)
		finder_expect_named(t, &h, "Row 0", "a new search")
	}
}

@(test)
test_a_field_names_no_row_that_is_not_there :: proc(t: ^testing.T) {
	app := Finder{named=true}
	h, ok := finder_open(t, &app)
	defer finder_close(&h, &app)
	if !ok { return }
	finder_expect_named(t, &h, "Row 0", "opened")
	finder_scroll(&h, &app, 1500)
	finder_expect_named(t, &h, "", "the row scrolled out of view")
	finder_scroll(&h, &app, 0)
	finder_expect_named(t, &h, "Row 0", "the row scrolled back")

	app.count = 0
	_ = refresh(&h)
	finder_expect_named(t, &h, "", "nothing matches")
	app.count = 100
	_ = refresh(&h)
	finder_expect_named(t, &h, "Row 0", "rows match again")

	app.selected = -1
	_ = refresh(&h)
	finder_expect_named(t, &h, "", "no current row")
	app.selected = 2
	_ = refresh(&h)
	finder_expect_named(t, &h, "Row 2", "a current row again")

	app.no_list = true
	_ = refresh(&h)
	finder_expect_named(t, &h, "", "the list closed")
	app.no_list = false
	_ = refresh(&h)
	finder_expect_named(t, &h, "Row 2", "the list opened again")
	app.named = false
	_ = refresh(&h)
	finder_expect_named(t, &h, "", "the list no longer names the field")
}

// Every publication costs the platform bridge work, and a screen reader may speak.
@(test)
test_naming_the_same_row_again_publishes_nothing_more :: proc(t: ^testing.T) {
	published: [2]u64
	for &count, index in published {
		app := Finder{named=index == 1, selected=3}
		h, ok := finder_open(t, &app)
		defer finder_close(&h, &app)
		if !ok { return }
		_ = refresh(&h)
		before := alicorn.semantic_revision(h.runtime)
		for _ in 0..<5 { _ = refresh(&h) }
		count = alicorn.semantic_revision(h.runtime)-before
	}
	testing.expect_value(t, published[1], published[0])
}
