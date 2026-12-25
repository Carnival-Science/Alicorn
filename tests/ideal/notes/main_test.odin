package main

import "core:testing"
import alicorn "alicorn:runtime"
import "alicorn:testui"
import ui "alicorn:ui"

@(test)
adds_and_deletes :: proc(t: ^testing.T) {
	app: App
	app.field, _ = ui.text_buffer("")
	defer { for n in app.notes { delete(n.text) }; delete(app.notes); ui.text_buffer_destroy(&app.field) }
	h, _ := testui.open(&app, render)
	defer testui.close(&h)
	for text in ([]string{"one", "two", "three"}) {
		testing.expect_value(t, testui.click(&h, "New note"), testui.Status.Ok)
		testing.expect_value(t, testui.step(&h, testui.Input{kind=.Text_Commit, text=text}), testui.Status.Ok)
		testing.expect_value(t, testui.press_key(&h, .Return), testui.Status.Ok)
		testing.expect_value(t, app.field.text, "")
	}
	testing.expect_value(t, len(app.notes), 3)
	log: ^alicorn.Node
	for _, n in h.runtime.nodes { if n.active && n.kind == .Scroll_Region { log = n } }
	alicorn.process_scroll(h.runtime, {x=log.bounds.x+5, y=log.bounds.y+5, delta_y=-3})
	_ = testui.advance_time(&h, 16_000_000)
	before := log.scroll_offset_y
	testing.expect_value(t, testui.click(&h, "Delete two"), testui.Status.Ok)
	testing.expect_value(t, len(app.notes), 2)
	testing.expect_value(t, app.notes[1].text, "three")
	after := f32(-1)
	for _, n in h.runtime.nodes { if n.active && n.kind == .Scroll_Region { after = n.scroll_offset_y } }
	testing.expect_value(t, after, before)
	testing.expect(t, before > 0)
}
