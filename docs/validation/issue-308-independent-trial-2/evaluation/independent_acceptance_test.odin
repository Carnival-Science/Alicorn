package main

import "core:fmt"
import "core:testing"
import "core:thread"
import alicorn "alicorn:runtime"
import ui "alicorn:ui"
import testui "alicorn:testui"

Trial_Handle :: testui.Test_Handle(App)

trial_open :: proc(t: ^testing.T, app: ^App, width: int = 760, height: int = 740, text_scale: f32 = 1) -> (Trial_Handle, bool) {
	h, status := testui.open(app, render, width=width, height=height, on_key=trial_key_adapter, on_wake=trial_wake_adapter)
	if !testing.expectf(t, status == .Ok, "open status %v", status) { return h, false }
	if text_scale != 1 {
		_ = alicorn.style_root_accessibility_observation_set(h.runtime,
			{ text_scale=text_scale, text_scale_known=true })
			status = testui.refresh(&h)
		if !testing.expectf(t, status == .Ok, "scaled refresh status %v", status) { return h, false }
	}
	return h, true
}

trial_close :: proc(h: ^Trial_Handle, app: ^App) {
	if app.worker != nil { thread.join(app.worker) }
	testui.close(h)
	trial_stop(app)
	ui.text_buffer_destroy(&app.label)
}

trial_find :: proc(t: ^testing.T, h: ^Trial_Handle, name: string, role: alicorn.Semantic_Role) -> (testui.Find_Result, bool) {
	result := testui.find(h, {role=role, name=name, match_role=true, match_name=true})
	ok := testing.expect(t, result.match == .Unique, fmt.tprintf("expected one %v named %q, got %v: %s", role, name, result.match, testui.last_turn_diagnostic(h)))
	return result, ok
}

trial_find_name :: proc(t: ^testing.T, h: ^Trial_Handle, name: string) -> (testui.Find_Result, bool) {
	result := testui.find(h, {name=name, match_name=true})
	ok := testing.expect(t, result.match == .Unique, fmt.tprintf("expected one control/text named %q, got %v: %s", name, result.match, testui.last_turn_diagnostic(h)))
	return result, ok
}

trial_click :: proc(t: ^testing.T, h: ^Trial_Handle, name: string, role: alicorn.Semantic_Role) -> bool {
	result, ok := trial_find(t, h, name, role)
	defer testui.destroy_find_result(&result)
	if !ok { return false }
	return testing.expect(t, testui.click(h, &result.element) == .Ok, fmt.tprintf("click %q: %s", name, testui.last_turn_diagnostic(h)))
}

trial_click_name :: proc(t: ^testing.T, h: ^Trial_Handle, name: string) -> bool {
	result, ok := trial_find_name(t, h, name)
	defer testui.destroy_find_result(&result)
	if !ok { return false }
	return testing.expect(t, testui.click(h, &result.element) == .Ok, fmt.tprintf("click %q: %s", name, testui.last_turn_diagnostic(h)))
}

trial_visible :: proc(t: ^testing.T, h: ^Trial_Handle, text: string) -> bool {
	result := testui.find_text(h, text)
	defer testui.destroy_find_result(&result)
	if !testing.expect(t, result.match == .Unique, testui.text_diagnostic(h, text, testui.expect_text(h, text))) { return false }
	report := testui.expect_visible_text(h, &result.element, text)
	return testing.expect(t, report.ok, testui.visible_text_diagnostic(report))
}

trial_key :: proc(t: ^testing.T, h: ^Trial_Handle, key: testui.Key) -> bool {
	status := testui.step(h, {kind=.Key, key=key})
	return testing.expect(t, status == .Ok, testui.last_turn_diagnostic(h))
}

trial_find_monitoring :: proc(t: ^testing.T, h: ^Trial_Handle, name: string) -> (testui.Find_Result, bool) {
	candidates := [2]string{name, fmt.tprintf("✓ %s", name)}
	for candidate in candidates {
		result := testui.find(h, {role=.Button, name=candidate, match_role=true, match_name=true})
		if result.match == .Unique { return result, true }
		testui.destroy_find_result(&result)
	}
	testing.expect(t, false, fmt.tprintf("Monitoring option %q was not published", name))
	return {}, false
}

@(test)
independent_initial_layout_reorder_and_identity :: proc(t: ^testing.T) {
	app := trial_new_app()
	h, opened := trial_open(t, &app)
	if !opened { return }
	defer trial_close(&h, &app)

	field, field_ok := trial_find(t, &h, "Session label", .Text_Field)
	defer testui.destroy_find_result(&field)
	if field_ok { testing.expect_value(t, field.element.value, "Marshlight — Session 04") }

	names := [4]string{"Footsteps", "Closing call", "Wind pass", "Opening ambience"}
	elements: [4]testui.Element
	for i in 0..<4 {
		result, ok := trial_find(t, &h, names[i], .Checkbox)
		if ok { elements[i] = result.element }
		testui.destroy_find_result(&result)
	}
	for i in 1..<4 { testing.expect(t, elements[i-1].tree_order < elements[i].tree_order, "initial rundown order matches maintained brief") }
	before_checked := [4]bool{.Checked in elements[0].states, .Checked in elements[1].states, .Checked in elements[2].states, .Checked in elements[3].states}
	testing.expect(t, before_checked == [4]bool{false, true, false, true}, "enabled defaults stay with canonical recordings")
	if !trial_click(t, &h, "Footsteps", .Checkbox) || !trial_click(t, &h, "Reverse rundown", .Button) { return }
	for i in 0..<4 {
		after, ok := trial_find(t, &h, names[i], .Checkbox)
		if ok {
			testing.expect(t, elements[i].visual_node != 0 && elements[i].visual_node == after.element.visual_node && elements[i].semantic_id == after.element.semantic_id,
				fmt.tprintf("%s keeps retained visual and semantic identity", names[i]))
			expected := before_checked[i]
			if i == 0 { expected = !expected }
			testing.expect(t, (.Checked in after.element.states) == expected, fmt.tprintf("%s state remains attached after reorder", names[i]))
		}
		testui.destroy_find_result(&after)
	}
	first, first_ok := trial_find(t, &h, "Opening ambience", .Checkbox)
	last, last_ok := trial_find(t, &h, "Footsteps", .Checkbox)
	if first_ok && last_ok { testing.expect(t, first.element.tree_order < last.element.tree_order, "reverse changes display order") }
	testui.destroy_find_result(&first)
	testui.destroy_find_result(&last)
}

@(test)
independent_text_menu_dialog_and_focus :: proc(t: ^testing.T) {
	app := trial_new_app()
	h, opened := trial_open(t, &app)
	if !opened { return }
	defer trial_close(&h, &app)

	field, field_ok := trial_find(t, &h, "Session label", .Text_Field)
	if !field_ok { testui.destroy_find_result(&field); return }
	if !testing.expect(t, testui.click(&h, &field.element) == .Ok, "session label accepts focus") { testui.destroy_find_result(&field); return }
	testui.destroy_find_result(&field)
	if !trial_key(t, &h, .Select_All) { return }
	if !testing.expect_value(t, testui.step(&h, {kind=.Text_Preedit, text="日", composition_length_char=1}), testui.Status.Ok) { return }
	if !testing.expect_value(t, testui.step(&h, {kind=.Text_Commit, text="Field 日本語"}), testui.Status.Ok) { return }
	field, field_ok = trial_find(t, &h, "Session label", .Text_Field)
	if field_ok { testing.expect_value(t, field.element.value, "Field 日本語") }
	testui.destroy_find_result(&field)

	actions, actions_ok := trial_find(t, &h, "Actions", .Button)
	if !actions_ok { testui.destroy_find_result(&actions); return }
	actions_id := actions.element.visual_node
	testui.destroy_find_result(&actions)
	if !trial_click(t, &h, "Actions", .Button) { return }
	menu := testui.find(&h, {role=.Menu, match_role=true})
	item := testui.find(&h, {role=.Menu_Item, name="Reset rundown", match_role=true, match_name=true})
	testing.expect(t, menu.match == .Unique && item.match == .Unique, "Actions publishes Menu and Menu_Item semantics")
	testui.destroy_find_result(&menu)
	testui.destroy_find_result(&item)
	item2, item_ok := trial_find(t, &h, "Reset rundown", .Menu_Item)
	if !item_ok {
		testui.destroy_find_result(&item2)
		item2, item_ok = trial_find(t, &h, "Reset rundown", .Button)
	}
	if item_ok { _ = testui.click(&h, &item2.element) }
	testui.destroy_find_result(&item2)
	testing.expect(t, item_ok, "Reset rundown can be activated from Actions")
	if !item_ok { return }
	dialog := testui.find(&h, {role=.Dialog, match_role=true})
	testing.expect(t, dialog.match == .Unique, "confirmation publishes Dialog semantics")
	testui.destroy_find_result(&dialog)
	if !trial_key(t, &h, .Escape) { return }
	closed_dialog := testui.find(&h, {role=.Dialog, match_role=true})
	testing.expect(t, closed_dialog.match == .None, "Escape dismisses confirmation")
	testui.destroy_find_result(&closed_dialog)
	testing.expect(t, alicorn.focused_node(h.runtime) == actions_id, "confirmation Escape restores focus to its opener")
	field, field_ok = trial_find(t, &h, "Session label", .Text_Field)
	if field_ok { testing.expect_value(t, field.element.value, "Field 日本語") }
	testui.destroy_find_result(&field)
}

@(test)
independent_menu_escape_dismisses_and_can_reopen :: proc(t: ^testing.T) {
	app := trial_new_app()
	h, opened := trial_open(t, &app)
	if !opened { return }
	defer trial_close(&h, &app)
	actions, ok := trial_find(t, &h, "Actions", .Button)
	if !ok { testui.destroy_find_result(&actions); return }
	actions_id := actions.element.visual_node
	testui.destroy_find_result(&actions)
	if !trial_click(t, &h, "Actions", .Button) || !trial_key(t, &h, .Escape) { return }
	menu := testui.find(&h, {role=.Menu, match_role=true})
	testing.expect(t, menu.match == .None, "Escape dismisses the menu")
	testui.destroy_find_result(&menu)
	testing.expect(t, alicorn.focused_node(h.runtime) == actions_id, "Escape restores focus to Actions")
	if !trial_click(t, &h, "Actions", .Button) { return }
	menu = testui.find(&h, {role=.Menu, match_role=true})
	testing.expect(t, menu.match == .Unique, "Actions reopens after Escape")
	testui.destroy_find_result(&menu)
}

@(test)
independent_monitoring_keyboard_and_selection :: proc(t: ^testing.T) {
	app := trial_new_app()
	h, opened := trial_open(t, &app)
	if !opened { return }
	defer trial_close(&h, &app)

	stereo, stereo_ok := trial_find_monitoring(t, &h, "Stereo")
	mid, mid_ok := trial_find_monitoring(t, &h, "Mid-side")
	mono, mono_ok := trial_find_monitoring(t, &h, "Mono")
	if stereo_ok { testing.expect(t, .Selected in stereo.element.states, "Stereo is selected initially") }
	if mid_ok { testing.expect(t, .Selected not_in mid.element.states, "Mid-side is initially unselected") }
	if mono_ok { testing.expect(t, .Selected not_in mono.element.states, "Mono is initially unselected") }
	if !stereo_ok || !mid_ok || !mono_ok {
		testui.destroy_find_result(&stereo); testui.destroy_find_result(&mid); testui.destroy_find_result(&mono); return
	}
	mono_id := mono.element.visual_node
	_ = testui.click(&h, &mono.element)
	testui.destroy_find_result(&stereo); testui.destroy_find_result(&mid); testui.destroy_find_result(&mono)
	if !trial_key(t, &h, .Home) { return }
	stereo, stereo_ok = trial_find_monitoring(t, &h, "Stereo")
	if stereo_ok { testing.expect(t, .Selected in stereo.element.states, "Home selects Stereo from the Mono child") }
	testui.destroy_find_result(&stereo)
	testing.expect(t, alicorn.focused_node(h.runtime) == mono_id, "Home changes value without moving child focus")
	if !trial_key(t, &h, .End) { return }
	mono, mono_ok = trial_find_monitoring(t, &h, "Mono")
	if mono_ok { testing.expect(t, .Selected in mono.element.states, "End selects Mono from the still-focused child") }
	testui.destroy_find_result(&mono)
	testing.expect(t, alicorn.focused_node(h.runtime) == mono_id, "End changes value without moving child focus")
	if !trial_key(t, &h, .Tab) { return }
	focused_after_tab := alicorn.focused_node(h.runtime)
	testing.expect(t, focused_after_tab != mono_id, "Tab leaves Monitoring")
	if !trial_key(t, &h, .Home) { return }
	mono, mono_ok = trial_find_monitoring(t, &h, "Mono")
	if mono_ok { testing.expect(t, .Selected in mono.element.states, "Home outside Monitoring does not change its selection") }
	testui.destroy_find_result(&mono)
}

@(test)
independent_async_virtualization_compact_and_idle :: proc(t: ^testing.T) {
	app := trial_new_app()
	h, opened := trial_open(t, &app, width=430, height=540, text_scale=1.5)
	if !opened { return }
	defer trial_close(&h, &app)

	actions, actions_ok := trial_find(t, &h, "Actions", .Button)
	if actions_ok {
		bounds := actions.element.bounds
		testing.expect(t, bounds.x >= 0 && bounds.y >= 0 && bounds.x+bounds.w <= 430.5 && bounds.y+bounds.h <= 540.5,
			fmt.tprintf("Actions fit compact viewport, got %v", bounds))
	}
	testui.destroy_find_result(&actions)

	trial_start(&app)
	if app.worker != nil { thread.join(app.worker) }
	_ = testui.wake(&h)
	if !trial_visible(t, &h, "Library ready: 1000 takes") { return }
	if !trial_visible(t, &h, "Available for this take") { return }
	snapshot := alicorn.semantic_snapshot(h.runtime)
	take_count := 0
	for n in snapshot.nodes {
		if len(n.value) >= 5 && n.value[:5] == "Take " { take_count += 1 }
		if len(n.label) >= 5 && n.label[:5] == "Take " { take_count += 1 }
	}
	alicorn.semantic_snapshot_destroy(&snapshot)
	testing.expect(t, take_count > 0 && take_count < 80, fmt.tprintf("virtualized take labels %d", take_count))
	_ = testui.advance_time(&h, 1_000_000_000)
	idle := testui.last_turn(&h).work
	testing.expect(t, idle.descriptions_emitted == 0 && idle.reconcile_nodes_visited == 0 && idle.layout_nodes_visited == 0 && idle.paint_nodes_visited == 0,
		"settled library performs zero runtime work")
}
