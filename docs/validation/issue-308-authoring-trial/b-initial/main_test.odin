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
