package testui

// A control-wide Home/End recipe must inspect the focused node's ancestry.
// The focus intentionally remains on the first child while selection moves;
// checking only the focused child's identity is the negative implementation.

import "core:testing"
import "core:fmt"
import alicorn "alicorn:runtime"
import ui "alicorn:ui"

Authoring_Focus_App :: struct {
	selected: int,
	group: alicorn.Node_ID,
}

authoring_focus_render :: proc(app: ^Authoring_Focus_App, ctx: ^ui.UI) {
	selected_name := "Mono"
	if app.selected == 1 { selected_name = "Stereo" }
	ui.text(ctx, fmt.tprintf("Selected: %s", selected_name))
	{
		group, opened := ui.column_begin(ctx, key=ui.key_string("authoring-focus.group"), gap=4)
		defer ui.column_end(ctx, group)
		if opened {
			app.group = group.node
			if ui.button(ctx, "Mono", key=ui.key_string("authoring-focus.mono"), state=ui.Button_State{selected=app.selected == 0}) {
				app.selected = 0
			}
			if ui.button(ctx, "Stereo", key=ui.key_string("authoring-focus.stereo"), state=ui.Button_State{selected=app.selected == 1}) {
				app.selected = 1
			}
		}
	}
	if ui.button(ctx, "Outside", key=ui.key_string("authoring-focus.outside")) {}
}

authoring_focus_is_within :: proc(rt: ^alicorn.Runtime, focused, owner: alicorn.Node_ID) -> bool {
	for node := focused; node != 0; {
		if node == owner { return true }
		info, found := alicorn.node_info(rt, node)
		if !found { return false }
		node = info.parent
	}
	return false
}

authoring_focus_on_key :: proc(state: rawptr, rt: ^alicorn.Runtime, key: alicorn.Application_Key) -> bool {
	app := cast(^Authoring_Focus_App)state
	if key != .Home && key != .End { return false }
	focused := alicorn.focused_node(rt)
	if !authoring_focus_is_within(rt, focused, app.group) { return false }
	if key == .Home { app.selected = 0 } else { app.selected = 1 }
	return true
}

@(private="file")
authoring_focus_click :: proc(t: ^testing.T, h: ^Test_Handle(Authoring_Focus_App), name: string) -> (id: alicorn.Node_ID, ok: bool) {
	found := find(h, Query{role=.Button, name=name, match_role=true, match_name=true})
	defer destroy_find_result(&found)
	if !testing.expectf(t, found.match == .Unique, "button %q is present", name) { return 0, false }
	id = found.element.visual_node
	if !testing.expect(t, click(h, &found.element) == .Ok, "button should receive pointer input") { return id, false }
	return id, true
}

@(private="file")
authoring_focus_expect_text :: proc(t: ^testing.T, h: ^Test_Handle(Authoring_Focus_App), expected: string) {
	report := expect_text(h, expected)
	testing.expect(t, report.ok, text_diagnostic(h, expected, report))
}

@(test)
test_control_wide_home_end_works_from_any_focused_child :: proc(t: ^testing.T) {
	app := Authoring_Focus_App{selected=0}
	h, status := open_host(&app, authoring_focus_render, on_key=authoring_focus_on_key)
	if !testing.expect_value(t, status, Status.Ok) { return }
	defer close(&h)

	mono, ok := authoring_focus_click(t, &h, "Mono")
	if !ok { return }
	if !testing.expect(t, alicorn.focused_node(h.runtime) == mono, "Mono child owns focus before the command") { return }
	if !testing.expect(t, step(&h, Input{kind=.Key, key=.End}) == .Ok, "End is delivered") { return }
	authoring_focus_expect_text(t, &h, "Selected: Stereo")
	testing.expect(t, alicorn.focused_node(h.runtime) == mono,
		"selection changes while focus remains on Mono; a child-specific check would fail this case")
	if !testing.expect(t, step(&h, Input{kind=.Key, key=.Home}) == .Ok, "Home is delivered") { return }
	authoring_focus_expect_text(t, &h, "Selected: Mono")
	testing.expect(t, alicorn.focused_node(h.runtime) == mono,
		"Home is control-wide even when a different item is selected")
}

@(test)
test_control_wide_home_end_does_not_claim_keys_outside_the_control :: proc(t: ^testing.T) {
	app := Authoring_Focus_App{selected=0}
	h, status := open_host(&app, authoring_focus_render, on_key=authoring_focus_on_key)
	if !testing.expect_value(t, status, Status.Ok) { return }
	defer close(&h)

	_, ok := authoring_focus_click(t, &h, "Outside")
	if !ok { return }
	if !testing.expect(t, step(&h, Input{kind=.Key, key=.End}) == .Ok, "End is delivered") { return }
	testing.expect_value(t, app.selected, 0)
	authoring_focus_expect_text(t, &h, "Selected: Mono")
}
