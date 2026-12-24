package main

import "core:testing"
import "core:thread"
import "alicorn:testui"

@(test)
shows_the_result_after_a_wake :: proc(t: ^testing.T) {
	app: App
	h, _ := testui.open(&app, program)
	defer testui.close(&h) // runs on_stop, which joins the worker
	thread.join(app.worker)
	testing.expect_value(t, testui.wake(&h), testui.Status.Ok)
	testing.expect(t, testui.expect_text(&h, "Loaded").ok)
}
