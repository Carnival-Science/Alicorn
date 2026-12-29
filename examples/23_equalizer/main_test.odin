package main

import "core:testing"
import alicorn "alicorn:runtime"
import testui "alicorn:testui"

drawing_revision :: proc(t: ^testing.T, h: ^testui.Test_Handle(App)) -> u64 {
	node, found := alicorn.node_by_key(h.runtime, alicorn.key_string("response"), .Custom_Surface)
	testing.expect(t, found, "the response is on screen")
	surface, _ := alicorn.gpu_surface_context(h.runtime, node)
	return u64(surface.payload_revision)
}

// The stale check is on: each step also fails if the drawing shows old values.
@(test)
test_response_follows_the_controls :: proc(t: ^testing.T) {
	app := app_make()
	h, status := testui.open(&app, render, width=640, height=520, check_stale=true)
	defer testui.close(&h)
	if !testing.expect_value(t, status, testui.Status.Ok) { return }

	for name in ([?]string{"Low mid", "Bypass", "Show mids"}) {
		before := drawing_revision(t, &h)
		testing.expectf(t, testui.click(&h, name) == .Ok, "%s can be used", name)
		testing.expectf(t, drawing_revision(t, &h) > before, "%s redraws the response", name)
	}
	testing.expect(t, app.bands[1].gain != -3 && app.bypass && app.detail)

	before := drawing_revision(t, &h)
	testing.expect_value(t, testui.press_key(&h, .Tab), testui.Status.Ok)
	testing.expect_value(t, drawing_revision(t, &h), before)
	testing.expect_value(t, testui.resize(&h, 900, 520), testui.Status.Ok)
	testing.expect(t, drawing_revision(t, &h) > before, "a new width redraws it in the same turn")

	_ = testui.advance_time(&h, 3_000_000_000)
	_ = testui.advance_time(&h, 1_000_000_000)
	testing.expect_value(t, testui.last_turn(&h).work.descriptions_emitted, 0)
}
