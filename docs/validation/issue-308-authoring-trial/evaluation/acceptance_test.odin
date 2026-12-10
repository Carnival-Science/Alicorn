package main

import "core:fmt"
import "core:testing"
import "core:time"
import alicorn "alicorn:runtime"
import testui "alicorn:testui"

TRIAL_MAINTENANCE :: true
TRIAL_EXPLICIT_WAKE :: #config(TRIAL_EXPLICIT_WAKE, false)

Trial_Handle :: testui.Test_Handle(App)

trial_find :: proc(t: ^testing.T, h: ^Trial_Handle, name: string, role: alicorn.Semantic_Role) -> (testui.Find_Result, bool) {
	result := testui.find(h, {name=name, role=role, match_name=name != "", match_role=true})
	ok := testing.expect(t, result.match == .Unique, fmt.tprintf("expected one %v named %q, got %v: %s",
		role, name, result.match, testui.last_turn_diagnostic(h)))
	return result, ok
}

trial_click :: proc(t: ^testing.T, h: ^Trial_Handle, name: string, role := alicorn.Semantic_Role.Button) -> bool {
	result, found := trial_find(t, h, name, role)
	defer testui.destroy_find_result(&result)
	if !found { return false }
	status := testui.click(h, &result.element)
	return testing.expect(t, status == .Ok, testui.last_turn_diagnostic(h))
}

trial_key :: proc(t: ^testing.T, h: ^Trial_Handle, key: testui.Key) -> bool {
	status := testui.step(h, {kind=.Key, key=key})
	return testing.expect(t, status == .Ok, testui.last_turn_diagnostic(h))
}

trial_visible :: proc(t: ^testing.T, h: ^Trial_Handle, text: string) -> bool {
	result := testui.find_text(h, text)
	defer testui.destroy_find_result(&result)
	if !testing.expect(t, result.match == .Unique,
		testui.text_diagnostic(h, text, testui.expect_text(h, text))) { return false }
	report := testui.expect_visible_text(h, &result.element, text)
	return testing.expect(t, report.ok, testui.visible_text_diagnostic(report))
}

@(test)
test_trial_reorder_and_retention :: proc(t: ^testing.T) {
	app := trial_new_app()
	defer trial_dispose(&app)
	h, status := trial_open(&app, 720, 640, 1)
	defer testui.close(&h)
	if !testing.expect(t, status == .Ok, testui.last_turn_diagnostic(&h)) { return }

	studio, found_studio := trial_find(t, &h, trial_profile_name("Studio"), .Checkbox)
	travel, found_travel := trial_find(t, &h, trial_profile_name("Travel"), .Checkbox)
	live, found_live := trial_find(t, &h, trial_profile_name("Live"), .Checkbox)
	defer testui.destroy_find_result(&studio)
	defer testui.destroy_find_result(&travel)
	defer testui.destroy_find_result(&live)
	if !found_studio || !found_travel || !found_live { return }
	testing.expect(t, .Checked in studio.element.states && .Checked not_in travel.element.states &&
		.Checked in live.element.states, "profile defaults")
	if TRIAL_MAINTENANCE {
		testing.expect(t, travel.element.tree_order < live.element.tree_order &&
			live.element.tree_order < studio.element.tree_order, "maintenance order")
	} else {
		testing.expect(t, studio.element.tree_order < travel.element.tree_order &&
			travel.element.tree_order < live.element.tree_order, "original order")
	}
	if !trial_click(t, &h, trial_profile_name("Studio"), .Checkbox) { return }
	if !trial_click(t, &h, "Reverse profiles") { return }

	before_elements := [3]testui.Element{studio.element, travel.element, live.element}
	for before in before_elements {
		after, found := trial_find(t, &h, before.name, .Checkbox)
		defer testui.destroy_find_result(&after)
		if !found { continue }
		testing.expect(t, before.visual_node != 0 && before.visual_node == after.element.visual_node &&
			before.semantic_id == after.element.semantic_id, fmt.tprintf("same owner for %s after reorder", before.name))
		testing.expect(t, (.Checked in after.element.states) == (before.name == live.element.name),
			fmt.tprintf("checked state stayed with %s", before.name))
	}
	first, first_ok := trial_find(t, &h, trial_profile_name(TRIAL_MAINTENANCE ? "Studio" : "Live"), .Checkbox)
	last, last_ok := trial_find(t, &h, trial_profile_name(TRIAL_MAINTENANCE ? "Travel" : "Studio"), .Checkbox)
	defer testui.destroy_find_result(&first)
	defer testui.destroy_find_result(&last)
	if first_ok && last_ok {
		testing.expect(t, first.element.tree_order < last.element.tree_order, "display order reversed")
	}

	times: [21]i64
	for &duration in times {
		button, found := trial_find(t, &h, "Reverse profiles", .Button)
		defer testui.destroy_find_result(&button)
		if !found { return }
		start := time.tick_now()
		click_status := testui.click(&h, &button.element)
		duration = i64(time.tick_since(start))
		if !testing.expect(t, click_status == .Ok, testui.last_turn_diagnostic(&h)) { return }
	}
	for i in 1..<len(times) {
		j := i
		for j > 0 && times[j-1] > times[j] {
			times[j-1], times[j] = times[j], times[j-1]
			j -= 1
		}
	}
	active := testui.last_turn(&h).work
	if !testing.expect_value(t, testui.advance_time(&h, 1_000_000_000), testui.Status.Ok) { return }
	idle := testui.last_turn(&h).work
	testing.expect(t, idle.descriptions_emitted == 0 && idle.reconcile_nodes_visited == 0 &&
		idle.layout_nodes_visited == 0 && idle.paint_nodes_visited == 0, "settled scene performed work")
	fmt.println("TRIAL_REORDER", "p50_ns", times[10], "p95_ns", times[19],
		"descriptions", active.descriptions_emitted, "reconcile", active.reconcile_nodes_visited,
		"layout", active.layout_nodes_visited, "paint", active.paint_nodes_visited,
		"idle_descriptions", idle.descriptions_emitted, "idle_reconcile", idle.reconcile_nodes_visited,
		"idle_layout", idle.layout_nodes_visited, "idle_paint", idle.paint_nodes_visited)
}

@(test)
test_trial_text_menu_dialog_and_focus :: proc(t: ^testing.T) {
	app := trial_new_app()
	defer trial_dispose(&app)
	h, status := trial_open(&app, 720, 640, 1)
	defer testui.close(&h)
	if !testing.expect(t, status == .Ok, testui.last_turn_diagnostic(&h)) { return }

	field, field_ok := trial_find(t, &h, "Workspace name", .Text_Field)
	defer testui.destroy_find_result(&field)
	if !field_ok { return }
	testing.expect_value(t, field.element.value, "Studio session")
	if !testing.expect_value(t, testui.click(&h, &field.element), testui.Status.Ok) { return }
	testing.expect_value(t, alicorn.focused_node(h.runtime), field.element.visual_node)
	if !trial_key(t, &h, .Select_All) { return }
	constituent := testui.step(&h, {kind=.Text_Preedit, text="日", composition_length_char=1})
	testing.expect_value(t, constituent, testui.Status.Ok)
	if !testing.expect_value(t, testui.step(&h, {kind=.Text_Commit, text="Session 日本語"}), testui.Status.Ok) { return }
	edited, edited_ok := trial_find(t, &h, "Workspace name", .Text_Field)
	defer testui.destroy_find_result(&edited)
	if edited_ok {
		testing.expect_value(t, edited.element.value, "Session 日本語")
		visible := testui.expect_visible_text(&h, &edited.element, "Session 日本語")
		testing.expect(t, visible.ok, testui.visible_text_diagnostic(visible))
	}

	actions, actions_ok := trial_find(t, &h, "Actions", .Button)
	defer testui.destroy_find_result(&actions)
	if !actions_ok || !trial_click(t, &h, "Actions") { return }
	menu := testui.find(&h, {role=.Menu, match_role=true})
	defer testui.destroy_find_result(&menu)
	item := testui.find(&h, {role=.Menu_Item, name="Restore defaults", match_role=true, match_name=true})
	defer testui.destroy_find_result(&item)
	testing.expect(t, menu.match == .Unique && item.match == .Unique,
		"Actions must expose Menu and Menu_Item semantics")
	item_role := alicorn.Semantic_Role.Menu_Item
	if item.match != .Unique {
		// Continue probing dismissal and reset after recording the role failure.
		item_role = .Button
	}
	fmt.println("TRIAL_MENU_NATIVE_POPUP", alicorn.context_menu_is_open(h.runtime))
	if !trial_key(t, &h, .Escape) { return }
	testing.expect_value(t, alicorn.focused_node(h.runtime), actions.element.visual_node)
	closed := testui.find(&h, {name="Restore defaults", match_name=true})
	defer testui.destroy_find_result(&closed)
	testing.expect(t, closed.match == .None, "Escape closes Actions")
	if !trial_click(t, &h, "Actions") || !trial_click(t, &h, "Restore defaults", item_role) { return }

	dialog, _ := trial_find(t, &h, "", .Dialog)
	defer testui.destroy_find_result(&dialog)
	if !trial_key(t, &h, .Escape) { return }
	testing.expect_value(t, alicorn.focused_node(h.runtime), actions.element.visual_node)
	cancelled, cancelled_ok := trial_find(t, &h, "Workspace name", .Text_Field)
	defer testui.destroy_find_result(&cancelled)
	if cancelled_ok { testing.expect_value(t, cancelled.element.value, "Session 日本語") }
	if !trial_click(t, &h, "Actions") || !trial_click(t, &h, "Restore defaults", item_role) ||
		!trial_click(t, &h, trial_confirm_name()) { return }
	reset, reset_ok := trial_find(t, &h, "Workspace name", .Text_Field)
	defer testui.destroy_find_result(&reset)
	if reset_ok { testing.expect_value(t, reset.element.value, "Studio session") }
}

@(test)
test_trial_wake_virtualization_and_visible_text :: proc(t: ^testing.T) {
	app := trial_new_app()
	defer trial_dispose(&app)
	h, status := trial_open(&app, 720, 640, 1)
	defer testui.close(&h)
	if !testing.expect(t, status == .Ok, testui.last_turn_diagnostic(&h)) { return }

	ready := testui.expect_text(&h, "Presets ready: 1000")
	testing.expect(t, !ready.ok, "the catalog was not preloaded in the fixture")
	if !testing.expect(t, trial_adopt_catalog(t, &app, &h), "worker result adopted by the app wake callback") { return }
	if !trial_visible(t, &h, "Presets ready: 1000") { return }

	snapshot := alicorn.semantic_snapshot(h.runtime)
	defer alicorn.semantic_snapshot_destroy(&snapshot)
	preset_labels := 0
	for node in snapshot.nodes {
		if len(node.value) == len("Preset 0001") && node.value[:len("Preset ")] == "Preset " {
			preset_labels += 1
		}
		if len(node.label) == len("Preset 0001") && node.label[:len("Preset ")] == "Preset " {
			preset_labels += 1
		}
	}
	testing.expect(t, preset_labels > 0 && preset_labels < 80,
		fmt.tprintf("bounded catalog realization, got %d published labels", preset_labels))
}

@(test)
test_trial_compact_appearance_and_monitoring :: proc(t: ^testing.T) {
	app := trial_new_app()
	defer trial_dispose(&app)
	width, height, text_scale := 720, 640, f32(1)
	if TRIAL_MAINTENANCE { width, height, text_scale = 420, 520, 1.5 }
	h, status := trial_open(&app, width, height, text_scale)
	defer testui.close(&h)
	if !testing.expect(t, status == .Ok, testui.last_turn_diagnostic(&h)) { return }

	actions, actions_ok := trial_find(t, &h, "Actions", .Button)
	defer testui.destroy_find_result(&actions)
	if actions_ok {
		bounds := actions.element.bounds
		testing.expect(t, bounds.x >= 0 && bounds.y >= 0 && bounds.w > 0 && bounds.h > 0 &&
			bounds.x+bounds.w <= f32(width)+0.5 && bounds.y+bounds.h <= f32(height)+0.5,
			fmt.tprintf("Actions should remain reachable at %dx%d, got %v", width, height, bounds))
	}
	studio, studio_ok := trial_find(t, &h, trial_profile_name("Studio"), .Checkbox)
	defer testui.destroy_find_result(&studio)
	if studio_ok {
		node, found := alicorn.node_info(h.runtime, studio.element.visual_node)
		testing.expect(t, found && node.parent != 0 && node.bounds.w > 0 && node.bounds.h > 0,
			"profile has finalized geometry in its parent")
	}

	if !testing.expect(t, trial_adopt_catalog(t, &app, &h), "load presets for compact geometry") { return }
	_ = trial_visible(t, &h, "Presets ready: 1000")
	if TRIAL_MAINTENANCE { _ = trial_visible(t, &h, "Available for this session") }
	trial_monitoring(t, &h)
}
