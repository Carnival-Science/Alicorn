#+build !js
package main

import "core:testing"
import rt "alicorn:runtime"
import testui "alicorn:testui"
import ui "alicorn:ui"

open_desk :: proc(app: ^App, width := 960, height := 680) -> (testui.Test_Handle(App), testui.Status) {
	start(app, {})
	// The harness has no host scheduler. The archive test injects the
	// deadline and wake on the same turns on every run.
	app.archive.queued = true
	return testui.open(app, render, width=width, height=height,
		render_overlays=render_overlays,
		initialize=proc(data: rawptr, runtime: ^rt.Runtime) {
			initialize(cast(^App)data, runtime)
		},
		on_wake=proc(data: rawptr, runtime: ^rt.Runtime) {
			adopt_archive(cast(^App)data, ui.Application_Context(runtime))
		})
}

expect_turn :: proc(t: ^testing.T, h: ^testui.Test_Handle(App), status: testui.Status) -> bool {
	return testing.expectf(t, status == .Ok, "%v: %s", status, testui.last_turn_diagnostic(h))
}

find_control :: proc(h: ^testui.Test_Handle(App), role: rt.Semantic_Role, name: string) -> testui.Find_Result {
	return testui.find(h, {role=role, name=name, match_role=true, match_name=true})
}

click_control :: proc(t: ^testing.T, h: ^testui.Test_Handle(App), role: rt.Semantic_Role, name: string) -> bool {
	result := find_control(h, role, name)
	defer testui.destroy_find_result(&result)
	if !testing.expectf(t, result.match == .Unique, "Expected one %v named %q, got %v", role, name, result.match) {
		return false
	}
	return expect_turn(t, h, testui.click(h, &result.element))
}

expect_visible :: proc(t: ^testing.T, h: ^testui.Test_Handle(App), text: string) {
	result := testui.find_text(h, text)
	defer testui.destroy_find_result(&result)
	if !testing.expectf(t, result.match == .Unique, "Expected one text node for %q, got %v", text, result.match) {
		return
	}
	visible := testui.expect_visible_text(h, &result.element, text)
	testing.expect(t, visible.ok, testui.visible_text_diagnostic(visible))
}

@(test)
test_queue_reorders_the_same_piece_and_preserves_glaze :: proc(t: ^testing.T) {
	app: App
	h, status := open_desk(&app)
	defer stop(&app)
	defer testui.close(&h)
	if !expect_turn(t, &h, status) { return }

	testing.expect_value(t, app.order, [5]Piece_ID{.Celadon_Bowl, .Tall_Vase, .Tea_Set, .Wall_Tiles, .Moon_Jar})
	before := find_control(&h, .Checkbox, "Tea set")
	defer testui.destroy_find_result(&before)
	vase := find_control(&h, .Checkbox, "Tall vase")
	defer testui.destroy_find_result(&vase)
	testing.expect(t, .Checked in before.element.states)
	testing.expect(t, .Checked not_in vase.element.states)
	testing.expect(t, before.element.bounds.y > vase.element.bounds.y)

	if !click_control(t, &h, .Button, "Move Tea set up") { return }
	after := find_control(&h, .Checkbox, "Tea set")
	defer testui.destroy_find_result(&after)
	vase_after := find_control(&h, .Checkbox, "Tall vase")
	defer testui.destroy_find_result(&vase_after)
	testing.expect_value(t, after.element.semantic_id, before.element.semantic_id)
	testing.expect_value(t, app.order[1], Piece_ID.Tea_Set)
	testing.expect(t, after.element.bounds.y < vase_after.element.bounds.y)
	testing.expect(t, .Checked in after.element.states)
	testing.expect(t, .Checked not_in vase_after.element.states)
	if !click_control(t, &h, .Checkbox, "Tea set") { return }
	testing.expect(t, !app.glazed[.Tea_Set] && !app.glazed[.Tall_Vase] && app.glazed[.Moon_Jar])
}

@(test)
test_menus_confirm_or_cancel_on_the_chosen_piece :: proc(t: ^testing.T) {
	app: App
	h, status := open_desk(&app)
	defer stop(&app)
	defer testui.close(&h)
	if !expect_turn(t, &h, status) { return }
	expect_visible(t, &h, "Priority: none")

	if !click_control(t, &h, .Button, "Options for Tea set") { return }
	tea_options := app.options_nodes[.Tea_Set]
	if !expect_turn(t, &h, testui.step(&h, {kind=.Key, key=.Escape})) { return }
	testing.expect_value(t, rt.focused_node(h.runtime), tea_options)

	if !expect_turn(t, &h, testui.step(&h, {kind=.Key, key=.Return})) { return }
	if !click_control(t, &h, .Menu_Item, "Mark as priority") { return }
	expect_visible(t, &h, "Priority: Tea set")
	testing.expect_value(t, rt.focused_node(h.runtime), tea_options)
	if !click_control(t, &h, .Button, "Move Tea set up") { return }
	expect_visible(t, &h, "Priority: Tea set")

	if !click_control(t, &h, .Button, "Options for Tea set") { return }
	if !click_control(t, &h, .Menu_Item, "Remove piece…") { return }
	dialog := find_control(&h, .Dialog, "Remove Tea set?")
	defer testui.destroy_find_result(&dialog)
	testing.expect_value(t, dialog.match, testui.Find_Match.Unique)
	if !expect_turn(t, &h, testui.step(&h, {kind=.Key, key=.Escape})) { return }
	testing.expect_value(t, rt.focused_node(h.runtime), tea_options)
	testing.expect_value(t, app.count, 5)

	if !click_control(t, &h, .Button, "Options for Tea set") { return }
	if !click_control(t, &h, .Menu_Item, "Remove piece…") { return }
	if !click_control(t, &h, .Button, "Cancel") { return }
	testing.expect_value(t, rt.focused_node(h.runtime), tea_options)
	testing.expect_value(t, app.count, 5)

	if !click_control(t, &h, .Button, "Options for Tea set") { return }
	if !click_control(t, &h, .Menu_Item, "Remove piece…") { return }
	if !click_control(t, &h, .Button, "Remove") { return }
	testing.expect_value(t, app.count, 4)
	testing.expect_value(t, app.order[1], Piece_ID.Tall_Vase)
	testing.expect_value(t, app.priority, Piece_ID.None)
	expect_visible(t, &h, "Priority: none")
	removed := find_control(&h, .Checkbox, "Tea set")
	defer testui.destroy_find_result(&removed)
	testing.expect_value(t, removed.match, testui.Find_Match.None)
	testing.expect_value(t, rt.focused_node(h.runtime), app.options_nodes[.Tall_Vase])
}

@(test)
test_potter_and_cone_are_keyboard_accessible_at_large_text :: proc(t: ^testing.T) {
	app := App{large_text=true}
	h, status := open_desk(&app, 430, 540)
	defer stop(&app)
	defer testui.close(&h)
	if !expect_turn(t, &h, status) { return }
	testing.expect_value(t, rt.style_environment_snapshot(h.runtime).text_scale, f32(1.5))
	if !expect_turn(t, &h, testui.set_appearance(&h, {
		color_scheme=.Dark, text_scale=1.5, text_scale_known=true,
	})) { return }

	field := find_control(&h, .Text_Field, "Potter")
	defer testui.destroy_find_result(&field)
	testing.expect_value(t, field.element.value, "Ana Müller — Studio 2")
	for name in CONE_NAMES {
		option := find_control(&h, .List_Box_Option, name)
		defer testui.destroy_find_result(&option)
		testing.expect(t, testui.expect_visible_text(&h, &option.element, name).ok)
		testing.expect_value(t, .Selected in option.element.states, name == "Mid")
	}

	if !expect_turn(t, &h, testui.step(&h, {kind=.Key, key=.Tab})) { return }
	if !click_control(t, &h, .Text_Field, "Potter") { return }
	focused, _ := testui.application_has_text_focus(&h)
	testing.expect(t, focused)
	if !expect_turn(t, &h, testui.step(&h, {kind=.Key, key=.Select_All})) { return }
	if !expect_turn(t, &h, testui.step(&h, {kind=.Text_Commit, text="Zoë 陶器 — Ñ"})) { return }
	testing.expect_value(t, app.potter.text, "Zoë 陶器 — Ñ")

	if !click_control(t, &h, .List_Box_Option, "Low") { return }
	testing.expect_value(t, app.cone, Cone.Low)
	if !expect_turn(t, &h, testui.step(&h, {kind=.Key, key=.Right})) { return }
	testing.expect_value(t, app.cone, Cone.Mid)
	if !expect_turn(t, &h, testui.step(&h, {kind=.Key, key=.Right})) { return }
	testing.expect_value(t, app.cone, Cone.High)
	high := find_control(&h, .List_Box_Option, "High")
	defer testui.destroy_find_result(&high)
	testing.expect(t, .Selected in high.element.states)
	if !expect_turn(t, &h, testui.step(&h, {kind=.Semantic_Action, semantic_id=cone_id(.Low), semantic_action=.Select})) { return }
	testing.expect_value(t, app.cone, Cone.Low)
}

@(test)
test_worker_completion_virtualizes_archive_and_settles :: proc(t: ^testing.T) {
	app: App
	h, status := open_desk(&app)
	defer stop(&app)
	defer testui.close(&h)
	if !expect_turn(t, &h, status) { return }
	expect_visible(t, &h, "Preparing the firing archive…")
	testing.expect(t, !app.archive.ready)

	archive_deadline(&app, h.runtime, .Frequent)
	join_archive_worker(&app.archive)
	if !expect_turn(t, &h, testui.wake(&h)) { return }
	testing.expect(t, app.archive.ready)
	expect_visible(t, &h, "Archive ready: 2500 firings")
	viewport := find_control(&h, .List, "Firing archive records")
	defer testui.destroy_find_result(&viewport)
	if !testing.expect_value(t, viewport.match, testui.Find_Match.Unique) { return }
	testing.expect_value(t, viewport.element.logical_count, u64(2500))
	testing.expect(t, viewport.element.realized_last-viewport.element.realized_first <= 20)

	starting_row := find_control(&h, .List_Item, "Firing 0001")
	defer testui.destroy_find_result(&starting_row)
	testing.expect(t, testui.expect_visible_text(&h, &starting_row.element, "Firing 0001").ok)
	third_page := find_control(&h, .List_Item, "Firing 0040")
	defer testui.destroy_find_result(&third_page)
	testing.expect_value(t, third_page.match, testui.Find_Match.None)

	if !testing.expect_value(t, starting_row.match, testui.Find_Match.Unique) { return }
	bounds := starting_row.element.bounds
	if !expect_turn(t, &h, testui.step(&h, {kind=.Scroll,
		scroll={x=bounds.x+20, y=bounds.y+20, delta_y=-100000}})) { return }
	last := find_control(&h, .List_Item, "Firing 2500")
	defer testui.destroy_find_result(&last)
	testing.expect(t, testui.expect_visible_text(&h, &last.element, "Firing 2500").ok)
	first := find_control(&h, .List_Item, "Firing 0001")
	defer testui.destroy_find_result(&first)
	testing.expect_value(t, first.match, testui.Find_Match.None)
	if !expect_turn(t, &h, testui.step(&h, {kind=.Time_Advance, delta_ns=2_000_000_000})) { return }
	testing.expect_value(t, testui.last_turn(&h).descriptions, 0)
}
