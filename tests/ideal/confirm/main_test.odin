package main

import "core:testing"
import "alicorn:testui"

@(test)
escape_cancels :: proc(t: ^testing.T) {
	app: App
	h, _ := testui.open(&app, program)
	defer testui.close(&h)
	testing.expect_value(t, testui.click(&h, "Delete…"), testui.Status.Ok)
	testing.expect(t, app.asking)
	testing.expect_value(t, testui.press_key(&h, .Escape), testui.Status.Ok)
	testing.expect(t, !app.asking && !app.deleted)
}
