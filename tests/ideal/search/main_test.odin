package main

import "core:fmt"
import "core:testing"
import "alicorn:testui"
import ui "alicorn:ui"

@(test)
finds_and_chooses_with_the_keyboard :: proc(t: ^testing.T) {
	items: [60]string
	for &item, index in items { item = fmt.tprintf("item %02d", index) }
	query, _ := ui.text_buffer("")
	app := App{query=query, items=items[:]}
	defer ui.text_buffer_destroy(&app.query)
	h, _ := testui.open(&app, ui.Program(App){render=render, on_key=on_key})
	defer testui.close(&h)
	testing.expect_value(t, testui.click(&h, "Search"), testui.Status.Ok)
	for _ in 0..<40 { _ = testui.press_key(&h, .Down) }
	testing.expect(t, on_screen(&h, "item 40"), "the highlighted row should be on screen")
	expect_announced(t, &h, "item 40")
	_ = testui.press_key(&h, .Return)
	testing.expect_value(t, app.chosen, "item 40")

	testing.expect_value(t, testui.type_text(&h, "1"), testui.Status.Ok)
	testing.expect(t, on_screen(&h, "item 01"), "a new search should show its first match")
	expect_announced(t, &h, "item 01")
	_ = testui.press_key(&h, .Return)
	testing.expect_value(t, app.chosen, "item 01")
	testing.expect_value(t, testui.click(&h, "item 11"), testui.Status.Ok)
	testing.expect_value(t, app.chosen, "item 11")
}

on_screen :: proc(h: ^testui.Test_Handle(App), name: string) -> bool {
	found := testui.find(h, testui.Query{role=.Button, name=name, match_role=true, match_name=true})
	defer testui.destroy_find_result(&found)
	return found.match == .Unique
}

// The search field keeps the keyboard and names the highlighted row.
expect_announced :: proc(t: ^testing.T, h: ^testui.Test_Handle(App), name: string, loc := #caller_location) {
	field := testui.find(h, testui.Query{role=.Text_Field, name="Search", match_role=true, match_name=true})
	defer testui.destroy_find_result(&field)
	row := testui.find(h, testui.Query{role=.Button, name=name, match_role=true, match_name=true})
	defer testui.destroy_find_result(&row)
	testing.expect(t, field.element.focused, "focus should stay in the search field", loc=loc)
	testing.expect(t, row.match == .Unique && field.element.active_descendant_id == row.element.semantic_id,
		"assistive technology should be told which row Enter will choose", loc=loc)
}
