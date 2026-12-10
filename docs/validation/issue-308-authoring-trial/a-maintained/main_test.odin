package main

import "core:testing"
import alicorn "alicorn:runtime"
import ui "alicorn:ui"
import testui "alicorn:testui"

@(test)
test_profile_controls_keep_identity_and_reorder :: proc(t: ^testing.T) {
	name, ok := ui.text_buffer("Studio session")
	if !ok { return }
	app := App{workspace=name, profiles={Profile{"Travel", false}, Profile{"Live", true}, Profile{"Studio", true}}, stereo=true}
	defer ui.text_buffer_destroy(&app.workspace)
	h, status := testui.open(&app, render, width=760, height=780, render_overlays=render_overlays)
	defer testui.close(&h)
	if !testing.expect(t, status == .Ok, testui.last_turn_diagnostic(&h)) { return }
	profile_names := [3]string{"Travel", "Live", "Studio"}
	for name in profile_names {
		found := testui.find(&h, testui.Query{role=.Checkbox, name=name, match_role=true, match_name=true})
		defer testui.destroy_find_result(&found)
		testing.expect(t, found.match == .Unique, "profile checkbox should have its profile's stable accessible name")
	}
	reverse := testui.find(&h, testui.Query{role=.Button, name="Reverse profiles", match_role=true, match_name=true})
	defer testui.destroy_find_result(&reverse)
	testing.expect_value(t, testui.click(&h, &reverse.element), testui.Status.Ok)
	testing.expect(t, app.profiles[0].name == "Travel" && !app.profiles[0].enabled && app.profiles[1].name == "Live" && app.profiles[1].enabled, "display reorder must preserve profile state and identity")
}

@(test)
test_monitoring_pointer_selection :: proc(t: ^testing.T) {
	name, ok := ui.text_buffer("Studio session")
	if !ok { return }
	app := App{workspace=name, profiles={Profile{"Travel", false}, Profile{"Live", true}, Profile{"Studio", true}}, stereo=true}
	defer ui.text_buffer_destroy(&app.workspace)
	h, status := testui.open(&app, render)
	defer testui.close(&h)
	if status != .Ok { return }
	mono := testui.find(&h, testui.Query{role=.Button, name="Mono", match_role=true, match_name=true})
	defer testui.destroy_find_result(&mono)
	if mono.match == .Unique { testing.expect_value(t, testui.click(&h, &mono.element), testui.Status.Ok) }
	testing.expect(t, !app.stereo, "Mono activation should adopt the selected value")
}

test_handle_key :: proc(state: rawptr, rt: ^alicorn.Runtime, key: alicorn.Application_Key) -> bool {
	return handle_key(cast(^App)state, rt, key)
}

@(test)
test_restore_requires_confirmation_and_escape_dismisses :: proc(t: ^testing.T) {
	name, ok := ui.text_buffer("Renamed session")
	if !ok { return }
	app := App{workspace=name, profiles={Profile{"Travel", true}, Profile{"Live", false}, Profile{"Studio", false}}, stereo=true}
	defer ui.text_buffer_destroy(&app.workspace)
	h, status := testui.open(&app, render, width=760, height=780, render_overlays=render_overlays, on_key=test_handle_key)
	defer testui.close(&h)
	if status != .Ok { return }
	actions := testui.find(&h, testui.Query{role=.Button, name="Actions", match_role=true, match_name=true})
	defer testui.destroy_find_result(&actions)
	if actions.match != .Unique || testui.click(&h, &actions.element) != .Ok { testing.expect(t, false, "Actions should open the native retained menu"); return }
	item := testui.find(&h, testui.Query{role=.Button, name="Restore defaults", match_role=true, match_name=true})
	defer testui.destroy_find_result(&item)
	if item.match != .Unique || testui.click(&h, &item.element) != .Ok { testing.expect(t, false, "Restore defaults should be a menu command"); return }
	testing.expect(t, app.workspace.text == "Renamed session" && app.profiles[0].enabled && !app.profiles[1].enabled, "opening confirmation must not mutate preferences")
	_ = testui.step(&h, testui.Input{kind=.Key, key=.Escape})
	testing.expect(t, !app.confirm_open, "Escape should dismiss confirmation")

	testui.close(&h)
	h2, status2 := testui.open(&app, render, render_overlays=render_overlays)
	defer testui.close(&h2)
	if status2 != .Ok { return }
	actions2 := testui.find(&h2, testui.Query{role=.Button, name="Actions", match_role=true, match_name=true})
	defer testui.destroy_find_result(&actions2)
	if actions2.match == .Unique { _ = testui.click(&h2, &actions2.element) }
	item2 := testui.find(&h2, testui.Query{role=.Button, name="Restore defaults", match_role=true, match_name=true})
	defer testui.destroy_find_result(&item2)
	if item2.match == .Unique { _ = testui.click(&h2, &item2.element) }
	confirm := testui.find(&h2, testui.Query{role=.Button, name="Confirm", match_role=true, match_name=true})
	defer testui.destroy_find_result(&confirm)
	if confirm.match == .Unique { _ = testui.click(&h2, &confirm.element) }
	testing.expect(t, app.workspace.text == "Studio session" && !app.profiles[0].enabled && app.profiles[1].enabled && app.profiles[2].enabled, "Confirm should restore defaults")
}

@(test)
test_monitoring_home_end_keyboard_and_tab :: proc(t: ^testing.T) {
	name, ok := ui.text_buffer("Studio session")
	if !ok { return }
	app := App{workspace=name, profiles={Profile{"Travel", false}, Profile{"Live", true}, Profile{"Studio", true}}, stereo=true}
	defer ui.text_buffer_destroy(&app.workspace)
	h, status := testui.open(&app, render, on_key=test_handle_key)
	defer testui.close(&h)
	if status != .Ok { return }
	mono, mono_ok := alicorn.node_by_key(h.runtime, ui.key_string("Mono"), .Button)
	stereo, stereo_ok := alicorn.node_by_key(h.runtime, ui.key_string("Stereo"), .Button)
	if mono_ok { _ = alicorn.focus(h.runtime, mono); _ = testui.step(&h, testui.Input{kind=.Key, key=.Home}) }
	testing.expect(t, !app.stereo, "Home while Mono is focused should select Mono")
	if stereo_ok { _ = alicorn.focus(h.runtime, stereo); _ = testui.step(&h, testui.Input{kind=.Key, key=.End}) }
	testing.expect(t, app.stereo, "End while Stereo is focused should select Stereo")
	if stereo_ok { _ = alicorn.focus(h.runtime, stereo); _ = testui.step(&h, testui.Input{kind=.Key, key=.Tab}) }
	testing.expect(t, alicorn.focused_node(h.runtime) != stereo, "Tab should leave the Monitoring control")
}

@(test)
test_compact_text_scale_keeps_controls_and_status_available :: proc(t: ^testing.T) {
	name, ok := ui.text_buffer("Studio session")
	if !ok { return }
	app := App{workspace=name, profiles={Profile{"Travel", false}, Profile{"Live", true}, Profile{"Studio", true}}, stereo=true, text_scale=1.5, presets_ready=true, preset_count=PRESET_COUNT}
	for i in 0..<PRESET_COUNT { app.presets[i] = i }
	defer ui.text_buffer_destroy(&app.workspace)
	h, status := testui.open(&app, render, width=420, height=520)
	defer testui.close(&h)
	if !testing.expect(t, status == .Ok, testui.last_turn_diagnostic(&h)) { return }
	available := testui.expect_text(&h, "Available for this session")
	testing.expect(t, available.ok, "ready card should include the session availability note")
	actions := testui.find(&h, testui.Query{role=.Button, name="Actions", match_role=true, match_name=true})
	defer testui.destroy_find_result(&actions)
	testing.expect(t, actions.match == .Unique && actions.element.has_bounds, "Actions should stay reachable in compact enlarged-text layout")
	first := testui.expect_text(&h, "Preset 0001")
	testing.expect(t, first.ok, "the compact viewport should realize the beginning of the scrollable catalog")

}
