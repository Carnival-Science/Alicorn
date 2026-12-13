#+build !js
package main

import "core:testing"
import alicorn "alicorn:runtime"
import testui "alicorn:testui"
import ui "alicorn:ui"

open_desk :: proc(t: ^testing.T, state: ^App, width := 720, height := 790) -> (testui.Test_Handle(App), bool) {
	init_state(state)
	state.archive = .Preparing // Fixture controls when the completion is delivered.
	h, status := testui.open(state, render, width=width, height=height,
		render_overlays=render_overlays,
		initialize=proc(data: rawptr, rt: ^alicorn.Runtime) {
			state := cast(^App)data
			initialize(state, rt)
		},
		on_wake=proc(data: rawptr, rt: ^alicorn.Runtime) {
			receive_wake(cast(^App)data, ui.Application_Context(rt))
		})
	return h, testing.expectf(t, status == .Ok, "%v: %s", status, testui.last_turn_diagnostic(&h))
}

find_element :: proc(h: ^testui.Test_Handle(App), role: alicorn.Semantic_Role, name: string) -> testui.Find_Result {
	return testui.find(h, {role=role, match_role=true, name=name, match_name=true})
}

click_named :: proc(t: ^testing.T, h: ^testui.Test_Handle(App), role: alicorn.Semantic_Role, name: string) -> bool {
	found := find_element(h, role, name)
	defer testui.destroy_find_result(&found)
	if !testing.expectf(t, found.match == .Unique, "find %s: %v", name, found.match) { return false }
	status := testui.click(h, &found.element)
	return testing.expectf(t, status == .Ok, "click %s: %v: %s", name, status, testui.last_turn_diagnostic(h))
}

press :: proc(t: ^testing.T, h: ^testui.Test_Handle(App), key: testui.Key) -> bool {
	status := testui.step(h, {kind=.Key, key=key})
	return testing.expectf(t, status == .Ok, "%v: %v: %s", key, status, testui.last_turn_diagnostic(h))
}

expect_visible :: proc(t: ^testing.T, h: ^testui.Test_Handle(App), text: string) {
	found := testui.find_text(h, text)
	defer testui.destroy_find_result(&found)
	if !testing.expectf(t, found.match == .Unique, "find %s: %v", text, found.match) { return }
	visible := testui.expect_visible_text(h, &found.element, text)
	testing.expect(t, visible.ok, testui.visible_text_diagnostic(visible))
}

@(test)
potter_unicode_and_cone_input :: proc(t: ^testing.T) {
	state: App
	h, ok := open_desk(t, &state)
	defer stop(&state)
	defer testui.close(&h)
	if !ok { return }

	field := find_element(&h, .Text_Field, "Potter")
	defer testui.destroy_find_result(&field)
	testing.expect_value(t, field.element.value, INITIAL_POTTER)
	if !press(t, &h, .Tab) { return }
	testing.expect_value(t, alicorn.focused_node(h.runtime), field.element.visual_node)
	testing.expect_value(t, testui.step(&h, {kind=.Text_Commit, text="陶 É"}), testui.Status.Ok)
	edited := find_element(&h, .Text_Field, "Potter")
	defer testui.destroy_find_result(&edited)
	testing.expect_value(t, edited.element.value, INITIAL_POTTER+"陶 É")
	testing.expect(t, edited.element.focused)

	if !click_named(t, &h, .Combo_Box, "Cone") { return }
	names := [?]string{"Low", "Mid", "High"}
	for name in names {
		option := find_element(&h, .List_Box_Option, name)
		defer testui.destroy_find_result(&option)
		testing.expect_value(t, option.match, testui.Find_Match.Unique)
		testing.expect_value(t, .Selected in option.element.states, name == "Mid")
	}
	if !press(t, &h, .Down) || !press(t, &h, .Return) { return }
	testing.expect_value(t, state.cone, u64(3))
	if !press(t, &h, .Space) { return }
	high := find_element(&h, .List_Box_Option, "High")
	defer testui.destroy_find_result(&high)
	testing.expect(t, .Selected in high.element.states)
	if !click_named(t, &h, .List_Box_Option, "Low") { return }
	testing.expect_value(t, state.cone, u64(1))
}

@(test)
queue_reorder_preserves_piece_identity :: proc(t: ^testing.T) {
	state: App
	h, ok := open_desk(t, &state)
	defer stop(&state)
	defer testui.close(&h)
	if !ok { return }

	previous_y: f32 = -1
	initial_order := [?]Piece_ID{.Bowl, .Vase, .Tea, .Tiles, .Jar}
	for id in initial_order {
		checkbox := find_element(&h, .Checkbox, piece_names[id])
		defer testui.destroy_find_result(&checkbox)
		testing.expect_value(t, checkbox.match, testui.Find_Match.Unique)
		testing.expect(t, checkbox.element.bounds.y > previous_y)
		previous_y = checkbox.element.bounds.y
		testing.expect_value(t, .Checked in checkbox.element.states, id == .Tea || id == .Jar)
	}

	first_move := find_element(&h, .Button, "Move Celadon bowl up")
	defer testui.destroy_find_result(&first_move)
	testing.expect(t, .Disabled in first_move.element.states)
	before := find_element(&h, .Checkbox, "Tea set")
	defer testui.destroy_find_result(&before)
	if !click_named(t, &h, .Button, "Move Tea set up") { return }
	after := find_element(&h, .Checkbox, "Tea set")
	defer testui.destroy_find_result(&after)
	testing.expect_value(t, after.element.semantic_id, before.element.semantic_id)
	testing.expect_value(t, after.element.visual_node, before.element.visual_node)
	testing.expect(t, after.element.bounds.y < before.element.bounds.y)
	testing.expect(t, .Checked in after.element.states)
	testing.expect_value(t, state.order, [5]Piece_ID{.Bowl, .Tea, .Vase, .Tiles, .Jar})

	if !click_named(t, &h, .Checkbox, "Tea set") { return }
	testing.expect(t, !state.glazed[.Tea] && !state.glazed[.Vase] && state.glazed[.Jar])
}

@(test)
menu_priority_dialog_and_focus :: proc(t: ^testing.T) {
	state := App{text_scale=1.5, dark=true}
	h, ok := open_desk(t, &state, width=430, height=640)
	defer stop(&state)
	defer testui.close(&h)
	if !ok { return }

	expect_visible(t, &h, "Priority: none")
	if !click_named(t, &h, .Button, "Options for Tea set") { return }
	if !press(t, &h, .Escape) { return }
	testing.expect_value(t, alicorn.focused_node(h.runtime), state.options[.Tea])

	// The returned focus can reopen the same menu without a pointer.
	if !press(t, &h, .Return) || !click_named(t, &h, .Menu_Item, "Mark as priority") { return }
	expect_visible(t, &h, "Priority: Tea set")
	if !click_named(t, &h, .Button, "Options for Tea set") { return }
	if !click_named(t, &h, .Menu_Item, "Remove piece…") { return }
	dialog := find_element(&h, .Dialog, "Remove piece")
	defer testui.destroy_find_result(&dialog)
	testing.expect_value(t, dialog.match, testui.Find_Match.Unique)
	expect_visible(t, &h, "Remove Tea set from the queue?")
	if !press(t, &h, .Escape) { return }
	testing.expect_value(t, alicorn.focused_node(h.runtime), state.options[.Tea])
	testing.expect_value(t, state.piece_count, 5)

	if !click_named(t, &h, .Button, "Options for Tea set") { return }
	if !click_named(t, &h, .Menu_Item, "Remove piece…") || !click_named(t, &h, .Button, "Cancel") { return }
	testing.expect_value(t, alicorn.focused_node(h.runtime), state.options[.Tea])
	testing.expect_value(t, state.piece_count, 5)

	if !click_named(t, &h, .Button, "Options for Tea set") { return }
	if !click_named(t, &h, .Menu_Item, "Remove piece…") || !click_named(t, &h, .Button, "Remove") { return }
	removed := find_element(&h, .Checkbox, "Tea set")
	defer testui.destroy_find_result(&removed)
	testing.expect_value(t, removed.match, testui.Find_Match.None)
	testing.expect_value(t, state.order, [5]Piece_ID{.Bowl, .Vase, .Tiles, .Jar, .None})
	testing.expect_value(t, alicorn.focused_node(h.runtime), state.options[.Tiles])
	expect_visible(t, &h, "Priority: none")
}

@(test)
archive_wake_virtual_scroll_and_idle :: proc(t: ^testing.T) {
	state: App
	h, ok := open_desk(t, &state)
	defer stop(&state)
	defer testui.close(&h)
	if !ok { return }

	expect_visible(t, &h, "Preparing the firing archive…")
	prepare_archive(state.firings[:])
	state.work.complete = true
	testing.expect_value(t, testui.wake(&h), testui.Status.Ok)
	expect_visible(t, &h, "Archive ready: 2500 firings")
	expect_visible(t, &h, "Firing 0001")
	first := testui.find_text(&h, "Firing 0001")
	defer testui.destroy_find_result(&first)
	not_realized := testui.find_text(&h, "Firing 0100")
	defer testui.destroy_find_result(&not_realized)
	testing.expect_value(t, not_realized.match, testui.Find_Match.None)
	r := first.element.bounds
	testing.expect_value(t, testui.step(&h, {kind=.Scroll, scroll={x=r.x+12, y=r.y+4, delta_y=-100000}}), testui.Status.Ok)
	expect_visible(t, &h, "Firing 2500")
	retired := testui.find_text(&h, "Firing 0001")
	defer testui.destroy_find_result(&retired)
	testing.expect_value(t, retired.match, testui.Find_Match.None)
	testing.expect_value(t, testui.advance_time(&h, 1_000_000_000), testui.Status.Ok)
	testing.expect_value(t, h.last_turn.descriptions, 0)
	testing.expect(t, !alicorn.description_requested(h.runtime))
}
