package main

import "core:testing"
import testui "alicorn:testui"
import ui "alicorn:ui"
import alicorn "alicorn:runtime"

test_on_key :: proc(state: rawptr, rt: ^alicorn.Runtime, key: alicorn.Application_Key) -> bool { return on_key(cast(^App)state, rt, key) }

@(test)
test_reverse_preserves_profile_values :: proc(t: ^testing.T) {
	app := App{enabled={true, false, true}}
	h, status := testui.open(&app, render, width=760, height=780, on_key=test_on_key)
	defer testui.close(&h)
	if status != .Ok { testing.expect(t, false, "workbench should render"); return }
	reverse := testui.find(&h, testui.Query{role=.Button, name="Reverse profiles", match_role=true, match_name=true})
	defer testui.destroy_find_result(&reverse)
	if reverse.match != .Unique { testing.expect(t, false, "reverse action should be unique"); return }
	_ = testui.click(&h, &reverse.element)
	testing.expect(t, app.reversed && app.enabled == [3]bool{true, false, true}, "reversing rows must not transfer profile state")
}

@(test)
test_restore_defaults_requires_confirmation :: proc(t: ^testing.T) {
	app := App{enabled={false, true, false}, reversed=true}
	name, ok := ui.text_buffer("Renamed")
	if !ok { testing.expect(t, false, "workspace buffer should initialize"); return }
	defer ui.text_buffer_destroy(&name)
	app.workspace = name
	h, status := testui.open(&app, render, width=760, height=780, on_key=test_on_key)
	defer testui.close(&h)
	if status != .Ok { testing.expect(t, false, "workbench should render"); return }
	actions := testui.find(&h, testui.Query{role=.Button, name="Actions", match_role=true, match_name=true})
	defer testui.destroy_find_result(&actions)
	_ = testui.click(&h, &actions.element)
	restore := testui.find(&h, testui.Query{role=.Button, name="Restore defaults", match_role=true, match_name=true})
	defer testui.destroy_find_result(&restore)
	_ = testui.click(&h, &restore.element)
	testing.expect(t, app.confirm_open && app.workspace.text == "Renamed", "restore command should ask first and preserve current values")
}

@(test)
test_escape_dismisses_menu_and_restores_actions_focus :: proc(t: ^testing.T) {
	app := App{}
	name, ok := ui.text_buffer("Studio session")
	if !ok { testing.expect(t, false, "workspace buffer should initialize"); return }
	defer ui.text_buffer_destroy(&name)
	app.workspace = name
	h, status := testui.open(&app, render, width=760, height=780, on_key=test_on_key)
	defer testui.close(&h)
	if status != .Ok { testing.expect(t, false, "workbench should render"); return }
	actions := testui.find(&h, testui.Query{role=.Button, name="Actions", match_role=true, match_name=true})
	defer testui.destroy_find_result(&actions)
	if actions.match == .Unique { _ = testui.click(&h, &actions.element) }
	if !app.menu_open { testing.expect(t, false, "Actions should open the menu"); return }
	_ = testui.step(&h, testui.Input{kind=.Key, key=.Escape})
	testing.expect(t, !app.menu_open && h.runtime.focused == app.actions_node, "Escape should close the menu and restore focus to Actions")
}

@(test)
test_compact_enlarged_workbench_exposes_status_and_actions :: proc(t: ^testing.T) {
	name, ok := ui.text_buffer("Studio session")
	if !ok { testing.expect(t, false, "workspace buffer should initialize"); return }
	defer ui.text_buffer_destroy(&name)
	app := App{workspace=name, enabled={true, false, true}, catalog_ready=true, catalog_count=1000, text_scale=1.5}
	h, status := testui.open(&app, render, width=420, height=520, on_key=test_on_key)
	defer testui.close(&h)
	if status != .Ok { testing.expect(t, false, testui.last_turn_diagnostic(&h)); return }
	loaded := testui.expect_text(&h, "Presets ready: 1000")
	note := testui.expect_text(&h, "Available for this session")
	actions := testui.find(&h, testui.Query{role=.Button, name="Actions", match_role=true, match_name=true})
	defer testui.destroy_find_result(&actions)
	testing.expect(t, loaded.ok && note.ok && actions.match == .Unique, "compact enlarged-text layout should retain status content and Actions")
	if actions.match == .Unique { _ = testui.click(&h, &actions.element) }
	restore := testui.find(&h, testui.Query{role=.Button, name="Restore defaults", match_role=true, match_name=true})
	defer testui.destroy_find_result(&restore)
	if restore.match == .Unique { _ = testui.click(&h, &restore.element) }
	cancel := testui.find(&h, testui.Query{role=.Button, name="Cancel", match_role=true, match_name=true})
	defer testui.destroy_find_result(&cancel)
	testing.expect(t, app.confirm_open && cancel.match == .Unique, "Actions and its confirmation should be reachable in the compact viewport")
}

@(test)
test_monitor_home_end_shortcuts_only_while_control_focused :: proc(t: ^testing.T) {
	name, ok := ui.text_buffer("Studio session")
	if !ok { testing.expect(t, false, "workspace buffer should initialize"); return }
	defer ui.text_buffer_destroy(&name)
	app := App{workspace=name, enabled={true, false, true}, stereo=true}
	h, status := testui.open(&app, render, on_key=test_on_key)
	defer testui.close(&h)
	stereo := testui.find(&h, testui.Query{role=.Button, name="Stereo ✓", match_role=true, match_name=true})
	defer testui.destroy_find_result(&stereo)
	if stereo.match != .Unique { testing.expect(t, false, "Stereo should be selected initially"); return }
	testing.expect(t, alicorn.semantic_states_has(stereo.element.states, .Selected), "selected Monitoring value should publish its selected semantic state")
	_ = testui.click(&h, &stereo.element)
	_ = testui.step(&h, testui.Input{kind=.Key, key=.Home})
	testing.expect(t, !app.stereo, "Home should select Mono while the control has focus")
	_ = testui.step(&h, testui.Input{kind=.Key, key=.End})
	testing.expect(t, app.stereo, "End should select Stereo while the control has focus")
	_ = testui.step(&h, testui.Input{kind=.Key, key=.Tab})
	focused_after_tab := h.runtime.focused
	_ = testui.step(&h, testui.Input{kind=.Key, key=.Home})
	testing.expect(t, focused_after_tab != app.mono_node && focused_after_tab != app.stereo_node && app.stereo,
		"Tab should leave Monitoring and Home should stop affecting it")
}

@(test)
test_profile_order_and_travel_identity_after_reverse :: proc(t: ^testing.T) {
	name, ok := ui.text_buffer("Studio session")
	if !ok { testing.expect(t, false, "workspace buffer should initialize"); return }
	defer ui.text_buffer_destroy(&name)
	app := App{workspace=name, enabled={true, false, true}}
	h, status := testui.open(&app, render)
	defer testui.close(&h)
	if status != .Ok { testing.expect(t, false, "workbench should render"); return }
	travel := testui.find(&h, testui.Query{role=.Checkbox, name="Travel", match_role=true, match_name=true})
	live := testui.find(&h, testui.Query{role=.Checkbox, name="Live", match_role=true, match_name=true})
	studio := testui.find(&h, testui.Query{role=.Checkbox, name="Studio", match_role=true, match_name=true})
	defer testui.destroy_find_result(&travel)
	defer testui.destroy_find_result(&live)
	defer testui.destroy_find_result(&studio)
	if travel.match != .Unique || live.match != .Unique || studio.match != .Unique { testing.expect(t, false, "each profile should have one checkbox"); return }
	testing.expect(t, travel.element.bounds.y < live.element.bounds.y && live.element.bounds.y < studio.element.bounds.y, "initial rows should be Travel, Live, Studio")
	_ = testui.click(&h, &travel.element)
	reverse := testui.find(&h, testui.Query{role=.Button, name="Reverse profiles", match_role=true, match_name=true})
	defer testui.destroy_find_result(&reverse)
	_ = testui.click(&h, &reverse.element)
	testing.expect(t, app.enabled[int(Profile.Travel)] && app.enabled[int(Profile.Studio)] && app.enabled[int(Profile.Live)], "Travel's state should remain attached through reordering")
}
