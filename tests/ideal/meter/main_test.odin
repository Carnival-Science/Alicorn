package main

import "core:testing"
import "alicorn:testui"

@(test)
declares_its_surface :: proc(t: ^testing.T) {
	app: App
	h, status := testui.open(&app, program)
	defer testui.close(&h)
	testing.expect_value(t, status, testui.Status.Ok)
	testing.expect(t, app.meter != 0)
}
