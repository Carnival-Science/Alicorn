package main

import "core:testing"
import "alicorn:testui"
import ui "alicorn:ui"

@(test)
selects_a_row :: proc(t: ^testing.T) {
	query, _ := ui.text_buffer("")
	app := App{query=query, items={"apple", "apricot", "banana"}}
	defer ui.text_buffer_destroy(&app.query)
	h, _ := testui.open(&app, render)
	defer testui.close(&h)
	testing.expect_value(t, testui.click(&h, "banana"), testui.Status.Ok)
	testing.expect_value(t, app.selected, "banana")
}
