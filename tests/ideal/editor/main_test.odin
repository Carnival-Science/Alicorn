package main

import "core:testing"
import "alicorn:testui"

@(test)
window_requests_are_safe_without_a_host :: proc(t: ^testing.T) {
	app: App
	h, _ := testui.open(&app, render)
	defer testui.close(&h)
	testing.expect_value(t, testui.click(&h, "Open preview"), testui.Status.Ok)
	testing.expect_value(t, testui.click(&h, "Quit"), testui.Status.Ok)
}
