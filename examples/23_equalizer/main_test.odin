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

@(test)
test_a_band_is_dragged_on_the_response :: proc(t: ^testing.T) {
	app := app_make()
	h, status := testui.open(&app, render, width=640, height=520, check_stale=true)
	defer testui.close(&h)
	if !testing.expect_value(t, status, testui.Status.Ok) { return }
	marker :: proc(h: ^testui.Test_Handle(App), name: string) -> [2]f32 {
		found := testui.find(h, {role=.List_Box_Option, name=name, match_role=true, match_name=true})
		defer testui.destroy_find_result(&found)
		b := found.element.bounds
		return {b.x+b.w/2, b.y+b.h/2}
	}
	pointer :: proc(h: ^testui.Test_Handle(App), kind: alicorn.Pointer_Kind, at: [2]f32) {
		_ = testui.step(h, testui.Input{kind=.Pointer, pointer={kind=kind, x=at.x, y=at.y, button=alicorn.POINTER_BUTTON_PRIMARY if kind != .Move else 0, click_count=1}})
	}
	at := marker(&h, "High mid, +2.0 dB")
	pointer(&h, .Down, at)
	pointer(&h, .Move, at-{0, 50})
	testing.expect_value(t, app.bands[2].gain, 11) // 50 of 200 units are 9 dB
	pointer(&h, .Move, {at.x, 900})
	testing.expect_value(t, app.bands[2].gain, -MAX_DB) // also outside the canvas
	_ = testui.press_key(&h, .Escape)
	testing.expect_value(t, app.bands[2].gain, 2)
	pointer(&h, .Up, {at.x, 900})
	testing.expect_value(t, app.bands[2].gain, 2)

	// The keyboard goes from band to band, also when the view has moved them.
	testing.expect_value(t, testui.press_key(&h, .Right), testui.Status.Ok)
	testing.expect_value(t, app.band, 3)
	testing.expect_value(t, testui.click(&h, "Show mids"), testui.Status.Ok)
	pointer(&h, .Down, marker(&h, "Low mid, -3.0 dB"))
	testing.expect_value(t, app.band, 1)
}
