#+build !js
package main

import "core:testing"
import alicorn "alicorn:runtime"
import testui "alicorn:testui"
import ui "alicorn:ui"

find_role :: proc(h: ^testui.Test_Handle(App), role: alicorn.Semantic_Role, name: string = "") -> testui.Find_Result {
	return testui.find(h, {role=role, match_role=true, name=name, match_name=name != ""})
}

@(test)
test_large_text_preview_survives_host_appearance_update :: proc(t: ^testing.T) {
	app := App{text_scale=1.5}
	h, status := testui.open(&app, render, width=430, height=540)
	if !testing.expect_value(t, status, testui.Status.Ok) { return }
	defer testui.close(&h)

	heading := testui.find_text(&h, "Recording review")
	defer testui.destroy_find_result(&heading)
	if !testing.expect_value(t, heading.match, testui.Find_Match.Unique) { return }

	// A native host can publish its own scale after application startup.
	if !testing.expect_value(t, testui.set_appearance(&h, {text_scale=1, text_scale_known=true}), testui.Status.Ok) { return }
	updated := testui.find_text(&h, "Recording review")
	defer testui.destroy_find_result(&updated)
	testing.expect_value(t, updated.element.bounds.h, heading.element.bounds.h)

	// Without the preview, the same host scale must produce smaller text.
	app.text_scale = 0
	if !testing.expect_value(t, testui.refresh(&h), testui.Status.Ok) { return }
	normal := testui.find_text(&h, "Recording review")
	defer testui.destroy_find_result(&normal)
	testing.expect(t, normal.match == .Unique && normal.element.bounds.h < heading.element.bounds.h)
}

@(test)
test_compact_review_keeps_actions_and_status_visible :: proc(t: ^testing.T) {
	app := App{text_scale=1.5}
	h, status := testui.open_host(&app, render, width=750, height=600, render_overlays=render_overlays)
	defer testui.close(&h)
	if !testing.expectf(t, status == .Ok, "%v: %s", status, testui.last_turn_diagnostic(&h)) { return }
	if !testing.expect_value(t, testui.resize(&h, 430, 540), testui.Status.Ok) { return }

	testing.expect(t, testui.expect_text(&h, STATUS).ok)
	note := testui.find_text(&h, STATUS)
	defer testui.destroy_find_result(&note)
	testing.expect(t, testui.expect_visible_text(&h, &note.element, STATUS).ok)

	actions := find_role(&h, .Button, "Actions")
	defer testui.destroy_find_result(&actions)
	if !testing.expect_value(t, actions.match, testui.Find_Match.Unique) { return }
	bounds := actions.element.bounds
	testing.expect(t, actions.element.has_bounds && bounds.y >= 0 && bounds.y+bounds.h <= 540)

	// Publication still succeeds for text below the scroll clip.
	end_note := testui.find_text(&h, DETAIL)
	defer testui.destroy_find_result(&end_note)
	testing.expect(t, testui.expect_text(&h, DETAIL).ok)
	testing.expect(t, !testui.expect_visible_text(&h, &end_note.element, DETAIL).ok)
	if !testing.expect_value(t, testui.step(&h, {kind=.Scroll, scroll={x=50, y=180, delta_y=-1000}}),
		testui.Status.Ok) { return }
	revealed := testui.find_text(&h, DETAIL)
	defer testui.destroy_find_result(&revealed)
	testing.expect(t, testui.expect_visible_text(&h, &revealed.element, DETAIL).ok)
	after_scroll := find_role(&h, .Button, "Actions")
	defer testui.destroy_find_result(&after_scroll)
	testing.expect_value(t, after_scroll.element.bounds, bounds)
}

@(test)
test_overlay_roles_escape_and_focus :: proc(t: ^testing.T) {
	app := App{text_scale=1.5}
	h, status := testui.open_host(&app, render, width=430, height=540, render_overlays=render_overlays,
		on_pointer=proc(data: rawptr, rt: ^alicorn.Runtime, event: alicorn.Pointer_Event, target: alicorn.Node_ID) {
			on_pointer(cast(^App)data, ui.Application_Context(rt), event, target)
		})
	defer testui.close(&h)
	if !testing.expectf(t, status == .Ok, "%v: %s", status, testui.last_turn_diagnostic(&h)) { return }
	actions := find_role(&h, .Button, "Actions")
	defer testui.destroy_find_result(&actions)
	if !testing.expect_value(t, actions.match, testui.Find_Match.Unique) { return }
	if !testing.expect_value(t, testui.click(&h, &actions.element), testui.Status.Ok) { return }

	menu := find_role(&h, .Menu)
	defer testui.destroy_find_result(&menu)
	testing.expect_value(t, menu.match, testui.Find_Match.Unique)
	disabled := find_role(&h, .Menu_Item, "Publish review")
	defer testui.destroy_find_result(&disabled)
	testing.expect_value(t, disabled.match, testui.Find_Match.Unique)
	testing.expect(t, .Disabled in disabled.element.states)
	testing.expect_value(t, testui.step(&h, {kind=.Key, key=.Escape}), testui.Status.Ok)
	testing.expect_value(t, alicorn.focused_node(h.runtime), app.actions)

	bounds := actions.element.bounds
	if !testing.expect_value(t, testui.click_at(&h, bounds.x+bounds.w/2, bounds.y+bounds.h/2,
		alicorn.POINTER_BUTTON_SECONDARY), testui.Status.Ok) { return }
	review := find_role(&h, .Menu_Item, "Remove from queue…")
	defer testui.destroy_find_result(&review)
	if !testing.expect_value(t, review.match, testui.Find_Match.Unique) { return }
	if !testing.expect_value(t, testui.click(&h, &review.element), testui.Status.Ok) { return }

	dialog := find_role(&h, .Dialog, "Remove recording")
	defer testui.destroy_find_result(&dialog)
	testing.expect_value(t, dialog.match, testui.Find_Match.Unique)
	testing.expect_value(t, testui.step(&h, {kind=.Key, key=.Escape}), testui.Status.Ok)
	gone := find_role(&h, .Dialog, "Remove recording")
	defer testui.destroy_find_result(&gone)
	testing.expect_value(t, gone.match, testui.Find_Match.None)
	testing.expect_value(t, alicorn.focused_node(h.runtime), app.actions)
	testing.expect(t, !app.removed)
}
