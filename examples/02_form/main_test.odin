package main

import "core:testing"
import testui "alicorn:testui"
import ui "alicorn:ui"

@(test)
test_short_form_can_reach_and_use_reset :: proc(t: ^testing.T) {
	name, ok := ui.text_buffer("Alicorn")
	if !testing.expect(t, ok) { return }
	app := App{name=name}
	defer ui.text_buffer_destroy(&app.name)
	h, status := testui.open(&app, render, width=430, height=240)
	if !testing.expect_value(t, status, testui.Status.Ok) { return }
	defer testui.close(&h)

	// The last controls must remain reachable when text grows.
	if !testing.expect_value(t, testui.set_appearance(&h, {text_scale=1.5, text_scale_known=true}), testui.Status.Ok) { return }
	before := testui.find(&h, {role=.Button, name="Reset", match_role=true, match_name=true})
	defer testui.destroy_find_result(&before)
	if !testing.expect_value(t, before.match, testui.Find_Match.Unique) { return }
	if !testing.expect_value(t, testui.step(&h, {kind=.Scroll, scroll={x=60, y=90, delta_y=-1000}}), testui.Status.Ok) { return }
	reset := testui.find(&h, {role=.Button, name="Reset", match_role=true, match_name=true})
	defer testui.destroy_find_result(&reset)
	if !testing.expect_value(t, reset.match, testui.Find_Match.Unique) { return }
	testing.expect_value(t, reset.element.bounds, before.element.bounds)
	gain := testui.find_text(&h, "Gain: 0%")
	defer testui.destroy_find_result(&gain)
	testing.expect(t, testui.expect_visible_text(&h, &gain.element, "Gain: 0%").ok)
	visible := testui.expect_visible_text(&h, &reset.element, "Reset")
	testing.expect(t, visible.ok, testui.visible_text_diagnostic(visible))
	if !testing.expect_value(t, testui.click(&h, &reset.element), testui.Status.Ok) { return }
	testing.expect(t, app.show_grid && app.gain == 0.65)
	testing.expect_value(t, app.name.text, "Alicorn")
}
