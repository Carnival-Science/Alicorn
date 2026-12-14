package main

import "core:testing"
import alicorn "alicorn:runtime"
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
	settings := testui.find(&h, {role=.Scroll_View, name="Settings", match_role=true, match_name=true})
	defer testui.destroy_find_result(&settings)
	if !testing.expect(t, settings.match == .Unique,
		"the named scroll scope should be exposed as one accessible Scroll View") { return }
	if !testing.expect(t, alicorn.semantic_actions_has(settings.element.actions, .Focus),
		"the accessible Scroll View should advertise the focus action it supports") { return }
	if !testing.expect_value(t, testui.step(&h, {kind=.Semantic_Action,
		semantic_id=settings.element.semantic_id, semantic_action=.Focus}), testui.Status.Ok) { return }
	if !testing.expect(t, alicorn.focused_node(h.runtime) == settings.element.visual_node,
		"the accessible Focus action should focus the same retained scroll owner") { return }
	before := testui.find(&h, {role=.Button, name="Reset", match_role=true, match_name=true})
	defer testui.destroy_find_result(&before)
	if !testing.expect_value(t, before.match, testui.Find_Match.Unique) { return }
	if !testing.expect_value(t, testui.step(&h, {kind=.Scroll, scroll={x=60, y=90, delta_y=-1000}}), testui.Status.Ok) { return }
	region_id, region_found := alicorn.node_by_key(h.runtime, alicorn.key_string("form-settings"), .Scroll_Region)
	if !testing.expect(t, region_found, "the Settings scope should retain one stable scroll owner") { return }
	offset_before_resize := alicorn.scroll_region_offset(h.runtime, region_id)
	if !testing.expect(t, offset_before_resize > 0, "wheel input should retain a nonzero Settings scroll offset") { return }
	reset := testui.find(&h, {role=.Button, name="Reset", match_role=true, match_name=true})
	defer testui.destroy_find_result(&reset)
	if !testing.expect_value(t, reset.match, testui.Find_Match.Unique) { return }
	testing.expect_value(t, reset.element.bounds, before.element.bounds)
	gain := testui.find_text(&h, "Gain: 0%")
	defer testui.destroy_find_result(&gain)
	testing.expect(t, testui.expect_visible_text(&h, &gain.element, "Gain: 0%").ok)
	visible := testui.expect_visible_text(&h, &reset.element, "Reset")
	testing.expect(t, visible.ok, testui.visible_text_diagnostic(visible))
	if !testing.expect_value(t, testui.resize(&h, 430, 220), testui.Status.Ok) { return }
	if !testing.expect(t, alicorn.scroll_region_offset(h.runtime, region_id) == offset_before_resize,
		"resizing the viewport should preserve the retained offset when it remains in range") { return }
	resized_reset := testui.find(&h, {role=.Button, name="Reset", match_role=true, match_name=true})
	defer testui.destroy_find_result(&resized_reset)
	if !testing.expect_value(t, resized_reset.match, testui.Find_Match.Unique) { return }
	visible = testui.expect_visible_text(&h, &resized_reset.element, "Reset")
	if !testing.expect(t, visible.ok, testui.visible_text_diagnostic(visible)) { return }
	if !testing.expect_value(t, testui.click(&h, &resized_reset.element), testui.Status.Ok) { return }
	testing.expect(t, app.show_grid && app.gain == 0.65)
	testing.expect_value(t, app.name.text, "Alicorn")
}
