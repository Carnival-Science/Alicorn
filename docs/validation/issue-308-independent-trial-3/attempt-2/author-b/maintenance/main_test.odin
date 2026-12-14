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

	testing.expect_value(t, app.order, [5]Piece_ID{.Moon_Jar, .Wall_Tiles, .Celadon_Bowl, .Tea_Set, .Tall_Vase})
	testing.expect_value(t, app.glazed, [Piece_ID]bool{
		.None = false, .Celadon_Bowl = false, .Tall_Vase = false,
		.Tea_Set = true, .Wall_Tiles = false, .Moon_Jar = true,
	})
	before := find_control(&h, .Checkbox, "Tea set")
	defer testui.destroy_find_result(&before)
	bowl := find_control(&h, .Checkbox, "Celadon bowl")
	defer testui.destroy_find_result(&bowl)
	moon_jar := find_control(&h, .Checkbox, "Moon jar")
	defer testui.destroy_find_result(&moon_jar)
	testing.expect(t, .Checked in before.element.states)
	testing.expect(t, .Checked in moon_jar.element.states)
	testing.expect(t, .Checked not_in bowl.element.states)
	testing.expect(t, before.element.bounds.y > bowl.element.bounds.y)

	if !click_control(t, &h, .Button, "Move Tea set up") { return }
	after := find_control(&h, .Checkbox, "Tea set")
	defer testui.destroy_find_result(&after)
	bowl_after := find_control(&h, .Checkbox, "Celadon bowl")
	defer testui.destroy_find_result(&bowl_after)
	testing.expect_value(t, after.element.semantic_id, before.element.semantic_id)
	testing.expect_value(t, app.order[2], Piece_ID.Tea_Set)
	testing.expect(t, after.element.bounds.y < bowl_after.element.bounds.y)
	testing.expect(t, .Checked in after.element.states)
	testing.expect(t, .Checked not_in bowl_after.element.states)
	if !click_control(t, &h, .Checkbox, "Tea set") { return }
	testing.expect(t, !app.glazed[.Tea_Set] && !app.glazed[.Celadon_Bowl] && app.glazed[.Moon_Jar])
}

@(test)
test_menus_confirm_or_cancel_on_the_chosen_piece :: proc(t: ^testing.T) {
	app: App
	h, status := open_desk(&app)
	defer stop(&app)
	defer testui.close(&h)
	if !expect_turn(t, &h, status) { return }
	expect_visible(t, &h, "Priority: none")
	initial_undo := find_control(&h, .Button, "Undo remove")
	defer testui.destroy_find_result(&initial_undo)
	testing.expect_value(t, initial_undo.match, testui.Find_Match.None)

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
	testing.expect_value(t, app.order[2], Piece_ID.Celadon_Bowl)
	testing.expect_value(t, app.priority, Piece_ID.None)
	expect_visible(t, &h, "Priority: none")
	removed := find_control(&h, .Checkbox, "Tea set")
	defer testui.destroy_find_result(&removed)
	testing.expect_value(t, removed.match, testui.Find_Match.None)
	testing.expect_value(t, rt.focused_node(h.runtime), app.options_nodes[.Celadon_Bowl])

	if !click_control(t, &h, .Button, "Undo remove") { return }
	testing.expect_value(t, app.order, [5]Piece_ID{.Moon_Jar, .Wall_Tiles, .Tea_Set, .Celadon_Bowl, .Tall_Vase})
	restored := find_control(&h, .Checkbox, "Tea set")
	defer testui.destroy_find_result(&restored)
	testing.expect_value(t, restored.match, testui.Find_Match.Unique)
	testing.expect(t, .Checked in restored.element.states)
	testing.expect_value(t, rt.focused_node(h.runtime), app.options_nodes[.Tea_Set])
	used_undo := find_control(&h, .Button, "Undo remove")
	defer testui.destroy_find_result(&used_undo)
	testing.expect_value(t, used_undo.match, testui.Find_Match.None)
}

@(test)
test_only_the_latest_removal_is_undoable :: proc(t: ^testing.T) {
	app: App
	h, status := open_desk(&app)
	defer stop(&app)
	defer testui.close(&h)
	if !expect_turn(t, &h, status) { return }
	options := [2]string{"Options for Moon jar", "Options for Tall vase"}
	for name in options {
		if !click_control(t, &h, .Button, name) { return }
		if !click_control(t, &h, .Menu_Item, "Remove piece…") { return }
		if !click_control(t, &h, .Button, "Remove") { return }
	}
	if !click_control(t, &h, .Button, "Undo remove") { return }
	testing.expect_value(t, app.count, 4)
	testing.expect_value(t, app.order, [5]Piece_ID{.Wall_Tiles, .Celadon_Bowl, .Tea_Set, .Tall_Vase, .None})
	testing.expect(t, !app.glazed[.Tall_Vase])
}

@(test)
test_potter_and_cone_are_keyboard_accessible_at_large_text :: proc(t: ^testing.T) {
	app := App{large_text=true}
	h, status := open_desk(&app, 400, 560)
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
	for choice in Cone {
		name := CONE_NAMES[choice]
		if !click_control(t, &h, .List_Box_Option, name) { return }
		option := find_control(&h, .List_Box_Option, name)
		defer testui.destroy_find_result(&option)
		testing.expect_value(t, app.cone, choice)
		testing.expect_value(t, rt.focused_node(h.runtime), option.element.visual_node)
		if !expect_turn(t, &h, testui.step(&h, {kind=.Key, key=.Home})) { return }
		testing.expect_value(t, app.cone, Cone.Low)
		if !click_control(t, &h, .List_Box_Option, name) { return }
		if !expect_turn(t, &h, testui.step(&h, {kind=.Key, key=.End})) { return }
		testing.expect_value(t, app.cone, Cone.High)
		if !click_control(t, &h, .List_Box_Option, name) { return }
		if !expect_turn(t, &h, testui.step(&h, {kind=.Key, key=.Tab})) { return }
		moon_jar := find_control(&h, .Checkbox, "Moon jar")
		defer testui.destroy_find_result(&moon_jar)
		testing.expect_value(t, rt.focused_node(h.runtime), moon_jar.element.visual_node)
	}
	if !expect_turn(t, &h, testui.step(&h, {kind=.Key, key=.Home})) { return }
	testing.expect_value(t, app.cone, Cone.High)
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
	expect_visible(t, &h, "The kiln is free tonight")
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

@(test)
test_compact_status_stays_visible_while_the_workspace_scrolls :: proc(t: ^testing.T) {
	app := App{large_text=true}
	h, status := open_desk(&app, 400, 560)
	defer stop(&app)
	defer testui.close(&h)
	if !expect_turn(t, &h, status) { return }
	expect_visible(t, &h, "Priority: none")
	expect_visible(t, &h, "Preparing the firing archive…")
	not_ready := testui.find_text(&h, "The kiln is free tonight")
	defer testui.destroy_find_result(&not_ready)
	testing.expect_value(t, not_ready.match, testui.Find_Match.None)

	archive_deadline(&app, h.runtime, .Frequent)
	join_archive_worker(&app.archive)
	if !expect_turn(t, &h, testui.wake(&h)) { return }
	expect_visible(t, &h, "Archive ready: 2500 firings")
	expect_visible(t, &h, "The kiln is free tonight")
	if !expect_turn(t, &h, testui.step(&h, {kind=.Key, key=.Tab})) { return }
	if !expect_turn(t, &h, testui.step(&h, {kind=.Key, key=.End})) { return }
	expect_visible(t, &h, "Firing archive")
	if !expect_turn(t, &h, testui.step(&h, {kind=.Key, key=.Home})) { return }
	expect_visible(t, &h, "Kiln Desk")
	if !expect_turn(t, &h, testui.step(&h, {kind=.Scroll,
		scroll={x=120, y=160, delta_y=-190}})) { return }
	if !click_control(t, &h, .Button, "Options for Tall vase") { return }
	if !click_control(t, &h, .Menu_Item, "Mark as priority") { return }
	expect_visible(t, &h, "Priority: Tall vase")
	if !click_control(t, &h, .Button, "Options for Tall vase") { return }
	if !click_control(t, &h, .Menu_Item, "Remove piece…") { return }
	if !click_control(t, &h, .Button, "Remove") { return }
	expect_visible(t, &h, "Priority: none")
	expect_visible(t, &h, "Archive ready: 2500 firings")
	expect_visible(t, &h, "The kiln is free tonight")
	if !click_control(t, &h, .Button, "Undo remove") { return }
	testing.expect_value(t, app.order[4], Piece_ID.Tall_Vase)

	ready := testui.find_text(&h, "Archive ready: 2500 firings")
	defer testui.destroy_find_result(&ready)
	tonight := testui.find_text(&h, "The kiln is free tonight")
	defer testui.destroy_find_result(&tonight)
	testing.expect_value(t, ready.element.bounds.x, tonight.element.bounds.x)
	testing.expect_value(t, ready.element.bounds.w, tonight.element.bounds.w)
	testing.expect(t, tonight.element.bounds.y >= ready.element.bounds.y+ready.element.bounds.h)

	if !expect_turn(t, &h, testui.step(&h, {kind=.Scroll,
		scroll={x=20, y=160, delta_y=-10000}})) { return }
	expect_visible(t, &h, "Firing archive")
	first := find_control(&h, .List_Item, "Firing 0001")
	defer testui.destroy_find_result(&first)
	if !testing.expect_value(t, first.match, testui.Find_Match.Unique) { return }
	visible := testui.expect_visible_text(&h, &first.element, "Firing 0001")
	testing.expect(t, visible.ok, testui.visible_text_diagnostic(visible))
	expect_visible(t, &h, "Priority: none")
	expect_visible(t, &h, "Archive ready: 2500 firings")
	expect_visible(t, &h, "The kiln is free tonight")
	still_ready := testui.find_text(&h, "Archive ready: 2500 firings")
	defer testui.destroy_find_result(&still_ready)
	testing.expect_value(t, still_ready.element.bounds, ready.element.bounds)

	if !expect_turn(t, &h, testui.resize(&h, 250, 560)) { return }
	expect_visible(t, &h, "The kiln is free tonight")
	wrapped := testui.find_text(&h, "The kiln is free tonight")
	defer testui.destroy_find_result(&wrapped)
	testing.expect(t, wrapped.element.bounds.h > tonight.element.bounds.h)
}
