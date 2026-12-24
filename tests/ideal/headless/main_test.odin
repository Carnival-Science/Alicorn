package main

import "core:testing"
import "alicorn:testui"

// The test runs the same program the window runs: nothing is wired twice.
@(test)
the_shortcut_saves :: proc(t: ^testing.T) {
	app: App
	h, _ := testui.open(&app, program, width=400, height=300)
	defer testui.close(&h)
	testing.expect_value(t, testui.press_key(&h, .S, primary=true), testui.Status.Ok)
	testing.expect_value(t, app.saves, 1)
	testing.expect(t, testui.expect_text(&h, "Saved").ok)
}
