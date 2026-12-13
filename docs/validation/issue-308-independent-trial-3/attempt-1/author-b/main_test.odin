#+build !js
package main

import "core:fmt"
import "core:strings"
import "core:testing"
import alicorn "alicorn:runtime"
import testui "alicorn:testui"
import ui "alicorn:ui"

open_test :: proc(state: ^App, width := 920, height := 690) -> (testui.Test_Handle(App), testui.Status) {
	start(state, {})
	return testui.open(state, render, width=width, height=height, render_overlays=render_overlays,
		initialize=proc(data: rawptr, rt: ^alicorn.Runtime) { initialize(cast(^App)data, rt) },
		on_wake=proc(data: rawptr, rt: ^alicorn.Runtime) {
			platform_wake(cast(^App)data, ui.Application_Context(rt))
		})
}

find_role :: proc(h: ^testui.Test_Handle(App), role: alicorn.Semantic_Role, name: string) -> testui.Find_Result {
	return testui.find(h, {role=role, match_role=true, name=name, match_name=true})
}

click :: proc(t: ^testing.T, h: ^testui.Test_Handle(App), role: alicorn.Semantic_Role, name: string) -> bool {
	found := find_role(h, role, name)
	defer testui.destroy_find_result(&found)
	if !testing.expectf(t, found.match == .Unique, "Expected one %v named %s, got %v", role, name, found.match) { return false }
	status := testui.click(h, &found.element)
	return testing.expectf(t, status == .Ok, "Click %s: %v (%s)", name, status, testui.last_turn_diagnostic(h))
}

key :: proc(t: ^testing.T, h: ^testui.Test_Handle(App), input: testui.Key) -> bool {
	status := testui.step(h, {kind=.Key, key=input})
	return testing.expectf(t, status == .Ok, "Key %v: %v (%s)", input, status, testui.last_turn_diagnostic(h))
}

visible :: proc(t: ^testing.T, h: ^testui.Test_Handle(App), text: string) {
	found := testui.find_text(h, text)
	defer testui.destroy_find_result(&found)
	if !testing.expectf(t, found.match == .Unique, "Expected one text node for %s", text) { return }
	check := testui.expect_visible_text(h, &found.element, text)
	testing.expect(t, check.ok, fmt.tprintf("%s at %v: %s", text, found.element.bounds,
		testui.visible_text_diagnostic(check)))
}

@(test)
test_queue_keeps_checkbox_identity_when_rows_move :: proc(t: ^testing.T) {
	state: App
	h, status := open_test(&state)
	defer stop(&state)
	defer testui.close(&h)
	if !testing.expectf(t, status == .Ok, "%v", testui.last_turn_diagnostic(&h)) { return }

	tea := find_role(&h, .Checkbox, "Tea set")
	vase := find_role(&h, .Checkbox, "Tall vase")
	moon := find_role(&h, .Checkbox, "Moon jar")
	first_move := find_role(&h, .Button, "Move Celadon bowl up")
	defer testui.destroy_find_result(&tea)
	defer testui.destroy_find_result(&vase)
	defer testui.destroy_find_result(&moon)
	defer testui.destroy_find_result(&first_move)
	testing.expect(t, .Checked in tea.element.states && .Checked in moon.element.states)
	testing.expect(t, .Checked not_in vase.element.states)
	testing.expect(t, .Disabled in first_move.element.states)
	testing.expect(t, vase.element.bounds.y < tea.element.bounds.y)
	if !click(t, &h, .Button, "Move Tea set up") { return }

	tea_moved := find_role(&h, .Checkbox, "Tea set")
	vase_moved := find_role(&h, .Checkbox, "Tall vase")
	defer testui.destroy_find_result(&tea_moved)
	defer testui.destroy_find_result(&vase_moved)
	testing.expect_value(t, state.queue, [5]Piece{.Celadon, .Tea, .Vase, .Tiles, .Moon})
	testing.expect_value(t, tea_moved.element.semantic_id, tea.element.semantic_id)
	testing.expect_value(t, vase_moved.element.semantic_id, vase.element.semantic_id)
	testing.expect(t, tea_moved.element.bounds.y < vase_moved.element.bounds.y)
	testing.expect(t, .Checked in tea_moved.element.states && .Checked not_in vase_moved.element.states)
	if !click(t, &h, .Checkbox, "Tea set") { return }
	testing.expect(t, !state.glazed[.Tea] && !state.glazed[.Vase] && state.glazed[.Moon])
}

@(test)
test_menu_priority_and_confirmed_removal :: proc(t: ^testing.T) {
	state: App
	h, status := open_test(&state)
	defer stop(&state)
	defer testui.close(&h)
	if !testing.expectf(t, status == .Ok, "%v", testui.last_turn_diagnostic(&h)) { return }
	visible(t, &h, "Priority: none")
	if !click(t, &h, .Button, "Options for Tea set") { return }
	if !key(t, &h, .Escape) { return }
	testing.expect_value(t, alicorn.focused_node(h.runtime), state.options_buttons[.Tea])
	if !key(t, &h, .Return) || !click(t, &h, .Menu_Item, "Mark as priority") { return }
	visible(t, &h, "Priority: Tea set")

	for dismiss in ([2]bool{true, false}) {
		if !click(t, &h, .Button, "Options for Tea set") ||
			!click(t, &h, .Menu_Item, "Remove piece…") { return }
		dialog := find_role(&h, .Dialog, "Remove piece")
		defer testui.destroy_find_result(&dialog)
		testing.expect_value(t, dialog.match, testui.Find_Match.Unique)
		visible(t, &h, "Remove Tea set from the queue?")
		testing.expect_value(t, alicorn.focused_node(h.runtime), state.cancel_button)
		if dismiss {
			if !key(t, &h, .Escape) { return }
		} else {
			if !click(t, &h, .Button, "Cancel") { return }
		}
		testing.expect_value(t, state.queue_count, 5)
		testing.expect_value(t, alicorn.focused_node(h.runtime), state.options_buttons[.Tea])
	}
	if !click(t, &h, .Button, "Options for Tea set") ||
		!click(t, &h, .Menu_Item, "Remove piece…") ||
		!click(t, &h, .Button, "Remove") { return }
	gone := find_role(&h, .Checkbox, "Tea set")
	defer testui.destroy_find_result(&gone)
	testing.expect_value(t, gone.match, testui.Find_Match.None)
	testing.expect_value(t, state.queue, [5]Piece{.Celadon, .Vase, .Tiles, .Moon, .None})
	testing.expect_value(t, alicorn.focused_node(h.runtime), state.options_buttons[.Tiles])
	visible(t, &h, "Priority: none")
}

@(test)
test_unicode_potter_and_accessible_cone :: proc(t: ^testing.T) {
	state: App
	h, status := open_test(&state)
	defer stop(&state)
	defer testui.close(&h)
	if !testing.expectf(t, status == .Ok, "%v", testui.last_turn_diagnostic(&h)) { return }
	potter := find_role(&h, .Text_Field, "Potter")
	defer testui.destroy_find_result(&potter)
	testing.expect_value(t, potter.element.value, "Ana Müller — Studio 2")
	if !key(t, &h, .Tab) { return }
	testing.expect_value(t, alicorn.focused_node(h.runtime), state.potter_node)
	if !key(t, &h, .End) { return }
	testing.expect_value(t, testui.step(&h, {kind=.Text_Commit, text=" · 陶器 🏺"}), testui.Status.Ok)
	testing.expect_value(t, state.potter.text, "Ana Müller — Studio 2 · 陶器 🏺")
	if !key(t, &h, .Tab) || !key(t, &h, .Space) { return }
	for label in ([3]string{"Low", "Mid", "High"}) {
		option := find_role(&h, .List_Box_Option, label)
		defer testui.destroy_find_result(&option)
		testing.expect_value(t, option.match, testui.Find_Match.Unique)
		testing.expect_value(t, .Selected in option.element.states, label == "Mid")
	}
	if !key(t, &h, .End) || !key(t, &h, .Return) { return }
	testing.expect_value(t, state.cone, u64(3))
	if !click(t, &h, .Combo_Box, "Cone") || !click(t, &h, .List_Box_Option, "Low") { return }
	testing.expect_value(t, state.cone, u64(1))
}

@(test)
test_archive_is_bounded_and_scrolls_to_the_last_record :: proc(t: ^testing.T) {
	state: App
	h, status := open_test(&state)
	defer stop(&state)
	defer testui.close(&h)
	if !testing.expectf(t, status == .Ok, "%v", testui.last_turn_diagnostic(&h)) { return }
	visible(t, &h, "Preparing the firing archive…")
	prepare_archive(&state.archive)
	state.work.finished = true
	testing.expect_value(t, testui.wake(&h), testui.Status.Ok)
	visible(t, &h, "Archive ready: 2500 firings")
	visible(t, &h, "Firing 0001")

	snapshot := alicorn.semantic_snapshot(h.runtime)
	defer alicorn.semantic_snapshot_destroy(&snapshot)
	realized := 0
	for node in snapshot.nodes {
		if node.role == .Static_Text && strings.has_prefix(node.value, "Firing 0") { realized += 1 }
	}
	testing.expectf(t, realized > 0 && realized < 30, "Realized %d archive rows", realized)
	first := testui.find_text(&h, "Firing 0001")
	defer testui.destroy_find_result(&first)
	first_bounds := first.element.bounds
	testing.expect_value(t, testui.step(&h, {kind=.Scroll,
		scroll={x=first_bounds.x+10, y=first_bounds.y+10, delta_y=-100_000}}), testui.Status.Ok)
	visible(t, &h, "Firing 2500")
	testing.expect(t, !testui.expect_text(&h, "Firing 0001").ok)
	before_idle := alicorn.frame_stats_snapshot(h.runtime).frames_built
	testing.expect_value(t, testui.advance_time(&h, 1_000_000_000), testui.Status.Ok)
	testing.expect_value(t, alicorn.frame_stats_snapshot(h.runtime).frames_built, before_idle)
}

@(test)
test_compact_large_text_can_reach_queue_status :: proc(t: ^testing.T) {
	state := App{text_scale=1.5}
	h, status := open_test(&state, 430, 540)
	defer stop(&state)
	defer testui.close(&h)
	if !testing.expectf(t, status == .Ok, "%v", testui.last_turn_diagnostic(&h)) { return }
	if !click(t, &h, .Button, "Options for Celadon bowl") ||
		!click(t, &h, .Menu_Item, "Remove piece…") { return }
	visible(t, &h, "Remove Celadon bowl from the queue?")
	if !key(t, &h, .Escape) { return }
	testing.expect_value(t, testui.step(&h, {kind=.Scroll, scroll={x=100, y=410, delta_y=-11}}), testui.Status.Ok)
	visible(t, &h, "Priority: none")
}
