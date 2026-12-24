package main

import "core:testing"
import "alicorn:testui"

@(test)
counts :: proc(t: ^testing.T) {
	app: App
	h, _ := testui.open(&app, render)
	defer testui.close(&h)
	testing.expect_value(t, testui.click(&h, "Count: 0"), testui.Status.Ok)
	testing.expect_value(t, app.count, 1)
}
