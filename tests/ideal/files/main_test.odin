package main

import "core:testing"
import "alicorn:testui"

@(test)
opens_a_folder :: proc(t: ^testing.T) {
	sources := []Entry{{path="src/main.odin", name="main.odin"}}
	app := App{root={{path="src", name="src", children=sources}}}
	h, _ := testui.open(&app, render)
	defer testui.close(&h)
	testing.expect_value(t, testui.click(&h, "+ src"), testui.Status.Ok)
	testing.expect_value(t, testui.click(&h, "main.odin"), testui.Status.Ok)
	testing.expect_value(t, app.selected, "src/main.odin")
}
