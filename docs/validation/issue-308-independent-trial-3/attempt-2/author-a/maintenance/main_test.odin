#+build !js
package main

import "core:strings"
import "core:testing"
import alicorn "alicorn:runtime"
import testui "alicorn:testui"
import ui "alicorn:ui"

open_desk :: proc(t: ^testing.T, app: ^App) -> (testui.Test_Handle(App), bool) {
	start(app, {})
	h, status := testui.open(app, render, width=900, height=690, render_overlays=render_overlays,
		initialize=proc(data: rawptr, rt: ^alicorn.Runtime) {
			appearance_initialize(cast(^App)data, rt)
		},
		on_key=proc(data: rawptr, rt: ^alicorn.Runtime, key: alicorn.Application_Key) -> bool {
			return cone_key(cast(^App)data, rt, key)
		},
		on_wake=proc(data: rawptr, rt: ^alicorn.Runtime) {
			on_wake(cast(^App)data, ui.Application_Context(rt))
		})
	return h, testing.expectf(t, status == .Ok, "%v: %s", status, testui.last_turn_diagnostic(&h))
}

find_control :: proc(h: ^testui.Test_Handle(App), role: alicorn.Semantic_Role, name: string) -> testui.Find_Result {
	return testui.find(h, {role=role, match_role=true, name=name, match_name=true})
}

click_control :: proc(t: ^testing.T, h: ^testui.Test_Handle(App), role: alicorn.Semantic_Role, name: string) -> bool {
	result := find_control(h, role, name)
	defer testui.destroy_find_result(&result)
	if !testing.expectf(t, result.match == .Unique, "%s: %v", name, result.match) { return false }
	status := testui.click(h, &result.element)
	return testing.expectf(t, status == .Ok, "%s: %v (%s)", name, status, testui.last_turn_diagnostic(h))
}

visible_text :: proc(t: ^testing.T, h: ^testui.Test_Handle(App), value: string) {
	result := testui.find_text(h, value)
	defer testui.destroy_find_result(&result)
	if !testing.expectf(t, result.match == .Unique, "%s: %v", value, result.match) { return }
	report := testui.expect_visible_text(h, &result.element, value)
	testing.expect(t, report.ok, testui.visible_text_diagnostic(report))
}

@(test)
test_queue_preserves_identity_and_glaze_across_reordering :: proc(t: ^testing.T) {
	app := initial_app()
	h, ok := open_desk(t, &app)
	defer stop(&app)
	defer testui.close(&h)
	if !ok { return }

	order := [?]Piece_ID{.Moon_Jar, .Wall_Tiles, .Celadon_Bowl, .Tea_Set, .Tall_Vase}
	previous_y: f32 = -1
	for id in order {
		row := find_control(&h, .Checkbox, piece_names[id])
		defer testui.destroy_find_result(&row)
		testing.expect_value(t, row.match, testui.Find_Match.Unique)
		testing.expect_value(t, .Checked in row.element.states, id == .Tea_Set || id == .Moon_Jar)
		testing.expect(t, row.element.bounds.y > previous_y)
		previous_y = row.element.bounds.y
	}
	before := find_control(&h, .Checkbox, "Tea set")
	defer testui.destroy_find_result(&before)
	boundary := find_control(&h, .Button, "Move Moon jar up")
	defer testui.destroy_find_result(&boundary)
	testing.expect(t, .Disabled in boundary.element.states)

	if !click_control(t, &h, .Checkbox, "Tall vase") { return }
	if !click_control(t, &h, .Checkbox, "Tea set") { return }
	if !click_control(t, &h, .Button, "Move Tea set up") { return }

	after := find_control(&h, .Checkbox, "Tea set")
	defer testui.destroy_find_result(&after)
	testing.expect_value(t, before.element.semantic_id, after.element.semantic_id)
	testing.expect(t, after.element.bounds.y < before.element.bounds.y)
	testing.expect(t, .Checked not_in after.element.states)
	testing.expect_value(t, app.queue[2], Piece{.Tea_Set, false})
	testing.expect_value(t, app.queue[4], Piece{.Tall_Vase, true})
}

@(test)
test_piece_menu_priority_and_removal_paths :: proc(t: ^testing.T) {
	app := initial_app()
	h, ok := open_desk(t, &app)
	defer stop(&app)
	defer testui.close(&h)
	if !ok { return }

	visible_text(t, &h, "Priority: none")
	opener := app.options_nodes[.Tea_Set]
	if !click_control(t, &h, .Button, "Options for Tea set") { return }
	testing.expect(t, alicorn.context_menu_is_open(h.runtime))
	testing.expect_value(t, testui.step(&h, {kind=.Key, key=.Escape}), testui.Status.Ok)
	testing.expect(t, !alicorn.context_menu_is_open(h.runtime))
	testing.expect_value(t, alicorn.focused_node(h.runtime), opener)

	if !click_control(t, &h, .Button, "Options for Tea set") { return }
	if !click_control(t, &h, .Menu_Item, "Mark as priority") { return }
	visible_text(t, &h, "Priority: Tea set")

	for dismiss in 0..<3 {
		if !click_control(t, &h, .Button, "Options for Tea set") { return }
		if !click_control(t, &h, .Menu_Item, "Remove piece…") { return }
		dialog := find_control(&h, .Dialog, "Remove piece")
		defer testui.destroy_find_result(&dialog)
		testing.expect_value(t, dialog.match, testui.Find_Match.Unique)
		testing.expect_value(t, alicorn.focused_node(h.runtime), app.cancel_node)
		switch dismiss {
		case 0: testing.expect_value(t, testui.step(&h, {kind=.Key, key=.Escape}), testui.Status.Ok)
		case 1: if !click_control(t, &h, .Button, "Cancel") { return }
		case 2: if !click_control(t, &h, .Button, "Remove") { return }
		}
		gone := find_control(&h, .Dialog, "Remove piece")
		defer testui.destroy_find_result(&gone)
		testing.expect_value(t, gone.match, testui.Find_Match.None)
		expected_focus := opener if dismiss < 2 else app.options_nodes[.Tall_Vase]
		testing.expect_value(t, alicorn.focused_node(h.runtime), expected_focus)
		testing.expect_value(t, app.queue_count, 5 if dismiss < 2 else 4)
	}

	removed := find_control(&h, .Checkbox, "Tea set")
	defer testui.destroy_find_result(&removed)
	testing.expect_value(t, removed.match, testui.Find_Match.None)
	visible_text(t, &h, "Priority: none")
}

@(test)
test_unicode_potter_and_cone_selection :: proc(t: ^testing.T) {
	app := initial_app()
	h, ok := open_desk(t, &app)
	defer stop(&app)
	defer testui.close(&h)
	if !ok { return }

	field := find_control(&h, .Text_Field, "Potter")
	defer testui.destroy_find_result(&field)
	testing.expect_value(t, field.match, testui.Find_Match.Unique)
	testing.expect_value(t, field.element.value, "Ana Müller — Studio 2")
	testing.expect_value(t, testui.step(&h, {kind=.Key, key=.Tab}), testui.Status.Ok)
	// Page scrolling can also provide a focus stop. Enter the field through its named action.
	testing.expect_value(t, testui.step(&h, {kind=.Semantic_Action,
		semantic_id=field.element.semantic_id, semantic_action=.Focus}), testui.Status.Ok)
	testing.expect_value(t, alicorn.focused_node(h.runtime), app.potter_node)
	testing.expect_value(t, testui.step(&h, {kind=.Key, key=.End}), testui.Status.Ok)
	testing.expect_value(t, testui.step(&h, {kind=.Text_Commit, text=" 陶"}), testui.Status.Ok)
	testing.expect_value(t, app.potter.text, "Ana Müller — Studio 2 陶")
	testing.expect_value(t, testui.step(&h, {kind=.Semantic_Action,
		semantic_id=field.element.semantic_id, semantic_action=.Set_Value,
		semantic_text="Célia — Atelier 4"}), testui.Status.Ok)
	edited := find_control(&h, .Text_Field, "Potter")
	defer testui.destroy_find_result(&edited)
	testing.expect_value(t, edited.element.value, "Célia — Atelier 4")


	mid := find_control(&h, .List_Box_Option, "Mid")
	defer testui.destroy_find_result(&mid)
	testing.expect(t, .Selected in mid.element.states)
	if !click_control(t, &h, .List_Box_Option, "Low") { return }
	testing.expect_value(t, app.cone, Cone.Low)
	testing.expect_value(t, testui.step(&h, {kind=.Key, key=.Left}), testui.Status.Ok)
	testing.expect_value(t, app.cone, Cone.High)
	testing.expect_value(t, alicorn.focused_node(h.runtime), app.cone_nodes[.High])

	testing.expect_value(t, testui.resize(&h, 400, 560), testui.Status.Ok)
	testing.expect_value(t, testui.set_appearance(&h,
		{color_scheme=.Light, text_scale=1.5, text_scale_known=true}), testui.Status.Ok)
	for choice in Cone {
		option := find_control(&h, .List_Box_Option, cone_names[choice])
		defer testui.destroy_find_result(&option)
		testing.expect_value(t, option.match, testui.Find_Match.Unique)
		testing.expect_value(t, .Selected in option.element.states, choice == .High)
		bounds := option.element.bounds
		testing.expect(t, bounds.x >= 0 && bounds.y >= 0 && bounds.x+bounds.w <= 400 && bounds.y+bounds.h <= 560)
		report := testui.expect_visible_text(&h, &option.element, cone_names[choice])
		testing.expect(t, report.ok, testui.visible_text_diagnostic(report))
	}
}

@(test)
test_archive_publishes_once_and_realizes_a_window :: proc(t: ^testing.T) {
	app := initial_app()
	h, ok := open_desk(t, &app)
	defer stop(&app)
	defer testui.close(&h)
	if !ok { return }

	visible_text(t, &h, "Preparing the firing archive…")
	prepare_archive(&app, h.runtime, .Frequent)
	testing.expect_value(t, app.archive_state, Archive_State.Preparing)
	testing.expect_value(t, testui.wake(&h), testui.Status.Ok)
	visible_text(t, &h, "Archive ready: 2500 firings")
	visible_text(t, &h, "Firing 0001")

	snapshot := alicorn.semantic_snapshot(h.runtime)
	defer alicorn.semantic_snapshot_destroy(&snapshot)
	realized := 0
	for node in snapshot.nodes {
		if node.role == .Static_Text && len(node.value) == len(Firing{}) && strings.has_prefix(node.value, "Firing ") { realized += 1 }
	}
	testing.expectf(t, realized > 0 && realized <= 18, "realized %d archive records", realized)

	end_before := testui.find_text(&h, "Firing 2500")
	defer testui.destroy_find_result(&end_before)
	testing.expect_value(t, end_before.match, testui.Find_Match.None)

	// Scroll the realized viewport to the end and check the first record was retired.
	first := testui.find_text(&h, "Firing 0001")
	defer testui.destroy_find_result(&first)
	bounds := first.element.bounds
	testing.expect_value(t, testui.step(&h, {kind=.Scroll,
		scroll={x=bounds.x+6, y=bounds.y+4, delta_y=-100_000}}), testui.Status.Ok)
	visible_text(t, &h, "Firing 2500")
	first_after := testui.find_text(&h, "Firing 0001")
	defer testui.destroy_find_result(&first_after)
	testing.expect_value(t, first_after.match, testui.Find_Match.None)

	frames := alicorn.frame_stats_snapshot(h.runtime).frames_built
	testing.expect_value(t, testui.advance_time(&h, 10_000_000_000), testui.Status.Ok)
	testing.expect_value(t, alicorn.frame_stats_snapshot(h.runtime).frames_built, frames)
}

@(test)
test_undo_restores_latest_removed_piece_at_its_saved_position :: proc(t: ^testing.T) {
	app := initial_app()
	h, ok := open_desk(t, &app)
	defer stop(&app)
	defer testui.close(&h)
	if !ok { return }

	hidden := find_control(&h, .Button, "Undo remove")
	defer testui.destroy_find_result(&hidden)
	testing.expect_value(t, hidden.match, testui.Find_Match.None)

	if !click_control(t, &h, .Button, "Options for Wall tiles") { return }
	if !click_control(t, &h, .Menu_Item, "Remove piece…") { return }
	if !click_control(t, &h, .Button, "Remove") { return }
	if !click_control(t, &h, .Checkbox, "Celadon bowl") { return }
	if !click_control(t, &h, .Button, "Options for Celadon bowl") { return }
	if !click_control(t, &h, .Menu_Item, "Remove piece…") { return }
	if !click_control(t, &h, .Button, "Remove") { return }

	if !click_control(t, &h, .Button, "Move Tall vase up") { return }
	if !click_control(t, &h, .Button, "Undo remove") { return }

	testing.expect_value(t, app.queue_count, 4)
	testing.expect_value(t, app.queue, [5]Piece{
		{.Moon_Jar, true}, {.Celadon_Bowl, true}, {.Tall_Vase, false}, {.Tea_Set, true}, {},
	})
	restored := find_control(&h, .Checkbox, "Celadon bowl")
	defer testui.destroy_find_result(&restored)
	testing.expect_value(t, restored.match, testui.Find_Match.Unique)
	testing.expect(t, .Checked in restored.element.states)
	hidden_after := find_control(&h, .Button, "Undo remove")
	defer testui.destroy_find_result(&hidden_after)
	testing.expect_value(t, hidden_after.match, testui.Find_Match.None)
}

@(test)
test_cone_endpoints_and_tab_from_every_option :: proc(t: ^testing.T) {
	app := initial_app()
	h, ok := open_desk(t, &app)
	defer stop(&app)
	defer testui.close(&h)
	if !ok { return }

	for choice in Cone {
		if !click_control(t, &h, .List_Box_Option, cone_names[choice]) { return }
		testing.expect_value(t, alicorn.focused_node(h.runtime), app.cone_nodes[choice])
		testing.expect_value(t, testui.step(&h, {kind=.Key, key=.Home}), testui.Status.Ok)
		testing.expect_value(t, app.cone, Cone.Low)
		testing.expect_value(t, alicorn.focused_node(h.runtime), app.cone_nodes[.Low])

		if !click_control(t, &h, .List_Box_Option, cone_names[choice]) { return }
		testing.expect_value(t, testui.step(&h, {kind=.Key, key=.End}), testui.Status.Ok)
		testing.expect_value(t, app.cone, Cone.High)
		testing.expect_value(t, alicorn.focused_node(h.runtime), app.cone_nodes[.High])

		if !click_control(t, &h, .List_Box_Option, cone_names[choice]) { return }
		testing.expect_value(t, testui.step(&h, {kind=.Key, key=.Tab}), testui.Status.Ok)
		queue := find_control(&h, .Checkbox, "Moon jar")
		defer testui.destroy_find_result(&queue)
		testing.expect(t, queue.element.focused)
	}
	testing.expect_value(t, testui.step(&h, {kind=.Key, key=.Tab, modifiers={shift=true}}), testui.Status.Ok)
	testing.expect_value(t, alicorn.focused_node(h.runtime), app.cone_nodes[.High])
	testing.expect_value(t, testui.step(&h, {kind=.Key, key=.Tab, modifiers={shift=true}}), testui.Status.Ok)
	testing.expect_value(t, alicorn.focused_node(h.runtime), app.potter_node)
}

@(test)
test_compact_status_stays_visible_while_scrolling :: proc(t: ^testing.T) {
	app := initial_app()
	h, ok := open_desk(t, &app)
	defer stop(&app)
	defer testui.close(&h)
	if !ok { return }

	testing.expect_value(t, testui.resize(&h, 400, 560), testui.Status.Ok)
	testing.expect_value(t, testui.set_appearance(&h,
		{color_scheme=.Dark, text_scale=1.5, text_scale_known=true}), testui.Status.Ok)
	visible_text(t, &h, "Priority: none")
	visible_text(t, &h, "Preparing the firing archive…")
	prepare_archive(&app, h.runtime, .Frequent)
	testing.expect_value(t, testui.wake(&h), testui.Status.Ok)
	visible_text(t, &h, "Archive ready: 2500 firings")
	visible_text(t, &h, "The kiln is free tonight")

	testing.expect_value(t, testui.step(&h, {kind=.Scroll, scroll={x=200, y=480, delta_y=-100_000}}),
		testui.Status.Ok)
	visible_text(t, &h, "Firing archive")
	visible_text(t, &h, "Firing 0001")
	visible_text(t, &h, "Priority: none")
	visible_text(t, &h, "Archive ready: 2500 firings")
	visible_text(t, &h, "The kiln is free tonight")
}

@(test)
test_archive_status_detail_wraps_in_a_narrow_container :: proc(t: ^testing.T) {
	app := App{archive_state=.Ready}
	// Exercise the component without realizing archive rows.
	wide, wide_status := testui.open(&app, proc(app: ^App, ctx: ^ui.UI) {
		if ui.column(ctx, padding=12, gap=5) { kiln_status(ctx, app.archive_state == .Ready, ARCHIVE_COUNT) }
	}, width=400, height=240)
	defer testui.close(&wide)
	if !testing.expect_value(t, wide_status, testui.Status.Ok) { return }
	testing.expect_value(t, testui.set_appearance(&wide,
		{text_scale=1.5, text_scale_known=true}), testui.Status.Ok)

	detail := "The kiln is free tonight"
	wide_line := testui.find_text(&wide, detail)
	defer testui.destroy_find_result(&wide_line)
	if !testing.expect_value(t, wide_line.match, testui.Find_Match.Unique) { return }
	testing.expect_value(t, testui.resize(&wide, 180, 240), testui.Status.Ok)
	narrow_line := testui.find_text(&wide, detail)
	defer testui.destroy_find_result(&narrow_line)
	if !testing.expect_value(t, narrow_line.match, testui.Find_Match.Unique) { return }
	testing.expect(t, narrow_line.element.bounds.h > wide_line.element.bounds.h)
	visible_text(t, &wide, detail)
}
