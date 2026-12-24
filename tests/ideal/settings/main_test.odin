package main

import "core:testing"
import "alicorn:testui"
import ui "alicorn:ui"

@(test)
reset_restores_defaults :: proc(t: ^testing.T) {
	name, _ := ui.text_buffer("Untitled")
	app := App{name=name}
	defer ui.text_buffer_destroy(&app.name)
	h, _ := testui.open(&app, render)
	defer testui.close(&h)
	testing.expect_value(t, testui.click(&h, "Reset"), testui.Status.Ok)
	testing.expect(t, app.grid && app.volume == 0.5)
	testing.expect(t, testui.expect_text(&h, "Untitled at 50%").ok)
}
