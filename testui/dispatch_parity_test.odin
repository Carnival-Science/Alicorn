#+build !js
package testui

import "core:testing"
import alicorn "alicorn:runtime"
import ui "alicorn:ui"

// One regression test per way testui's input routing once differed from the
// SDL3 and web hosts. All three now call runtime/input_routing.odin, so these
// tests fail if that shared order changes back.

@(private="file")
App :: struct {
	// Options the test turns on.
	app_takes: bit_set[alicorn.Application_Key; u64],
	scope_keys: alicorn.Interaction_Key_Set,

	keys: [32]alicorn.Application_Key,
	key_count: int,
	text_keys: [32]alicorn.Application_Text_Navigation_Key,
	text_key_count: int,
	commits, preedits, cancels: int,
	preedit_start, preedit_end: int,
	scoped_keys, scoped_changes: int,
	scoped_key: alicorn.Application_Key,
	pointers, drags: int,
	pointer_had_key: bool,
	click_count: u8,
	value: f32,
	query: ui.Text_Buffer,
	submits: int,

	editor: alicorn.Node_ID,
}

@(private="file")
scope_text_change :: proc(state: rawptr, _: ^alicorn.Runtime, _: alicorn.Text_Change) -> bool {
	(cast(^App)state).scoped_changes += 1
	return false
}

@(private="file")
render :: proc(app: ^App, ctx: ^ui.UI) {
	if ui.column(ctx, padding=12, gap=8) {
		owner := ui.current_container(ctx)
		_ = ui.interaction_scope(ctx, owner, app, {keys=app.scope_keys, on_text_change=scope_text_change})
		for {
			event, found := ui.interaction_event_next(ctx, owner)
			if !found { break }
			if event.kind == .Key { app.scoped_keys += 1; app.scoped_key = event.key }
		}
		change := alicorn.slider_f32(ctx, "Value", app.value, 0, 10, step=1, key="slider")
		if change.changed { app.value = change.value }
		response := ui.text_field(ctx, "Find", &app.query, key="query")
		if response.submitted { app.submits += 1 }
		app.editor = alicorn.container_begin(ctx, .Scroll_Region, label="Editor", key="editor",
			style=alicorn.layout_style(width=200, height=40))
		_ = alicorn.text_input_target(ctx, app.editor)
		alicorn.container_end(ctx)
		_ = ui.button(ctx, "Other", key="other", width=120, height=32)
		// Drag declarations attach to the description still open for them.
		_, _ = alicorn.button_begin(ctx, "Source", key=alicorn.key_string("source"),
			style=alicorn.layout_style(width=120, height=32))
		_ = alicorn.semantic_bind(ctx, alicorn.Semantic_ID{namespace=701, value=11})
		_ = alicorn.drag_source(ctx, alicorn.Drag_Type(1), alicorn.Semantic_ID{namespace=701, value=11})
		alicorn.button_end(ctx)
		_, _ = alicorn.button_begin(ctx, "Target", key=alicorn.key_string("target"),
			style=alicorn.layout_style(width=120, height=32))
		_ = alicorn.semantic_bind(ctx, alicorn.Semantic_ID{namespace=701, value=12})
		_ = alicorn.drop_target(ctx, alicorn.Drag_Type(1), alicorn.Semantic_ID{namespace=701, value=12}, .On)
		alicorn.button_end(ctx)
	}
}

@(private="file")
on_key :: proc(state: rawptr, _: ^alicorn.Runtime, key: alicorn.Application_Key) -> bool {
	app := cast(^App)state
	app.keys[app.key_count] = key
	app.key_count += 1
	return key in app.app_takes
}

@(private="file")
on_text_key :: proc(
	state: rawptr, _: ^alicorn.Runtime, _: alicorn.Node_ID, event: alicorn.Application_Text_Key_Event,
) -> bool {
	app := cast(^App)state
	app.text_keys[app.text_key_count] = event.key
	app.text_key_count += 1
	return true
}

@(private="file")
on_text_input :: proc(
	state: rawptr, _: ^alicorn.Runtime, _: alicorn.Node_ID, event: alicorn.Application_Text_Input_Event,
) {
	app := cast(^App)state
	switch event.kind {
	case .Commit: app.commits += 1
	case .Preedit:
		app.preedits += 1
		app.preedit_start, app.preedit_end = event.selection_start_byte, event.selection_end_byte
	case .Cancel: app.cancels += 1
	}
}

@(private="file")
on_pointer :: proc(state: rawptr, _: ^alicorn.Runtime, event: alicorn.Pointer_Event, target: alicorn.Node_ID) {
	app := cast(^App)state
	app.pointers += 1
	app.click_count = event.click_count
	_, unkeyed := event.target_key.(alicorn.UI_Unkeyed)
	app.pointer_had_key = !unkeyed
}

@(private="file")
on_drag :: proc(state: rawptr, _: ^alicorn.Runtime, _: alicorn.Drag_Event) {
	(cast(^App)state).drags += 1
}

@(private="file")
start :: proc(t: ^testing.T, app: ^App, h: ^Test_Handle(App), loc := #caller_location) -> bool {
	app.query, _ = ui.text_buffer("")
	status: Status
	h^, status = open_host(app, render, width=480, height=480, on_key=on_key, on_text_key=on_text_key,
		on_text_input=on_text_input, on_pointer=on_pointer, on_drag=on_drag)
	return testing.expect_value(t, status, Status.Ok, loc=loc)
}

@(private="file")
finish :: proc(app: ^App, h: ^Test_Handle(App)) {
	close(h)
	ui.text_buffer_destroy(&app.query)
}

@(private="file")
node :: proc(h: ^Test_Handle(App), key: string, kind: alicorn.Node_Kind) -> alicorn.Node_ID {
	id, _ := alicorn.node_by_key(h.runtime, key, kind)
	return id
}

@(private="file")
focus_node :: proc(t: ^testing.T, h: ^Test_Handle(App), id: alicorn.Node_ID, loc := #caller_location) {
	testing.expect(t, alicorn.focus(h.runtime, id), "fixture focus", loc=loc)
	testing.expect_value(t, refresh(h), Status.Ok, loc=loc)
}

@(private="file")
press :: proc(
	t: ^testing.T, h: ^Test_Handle(App), key: Key, modifiers: alicorn.Input_Modifiers = {},
	loc := #caller_location,
) {
	status := step(h, Input{kind=.Key, key=key, modifiers=modifiers})
	testing.expectf(t, status == .Ok, "%v: %s", status, last_turn_diagnostic(h), loc=loc)
}

@(private="file")
primary :: proc() -> alicorn.Input_Modifiers {
	when ODIN_OS == .Darwin { return {super=true} } else { return {control=true} }
}

@(private="file")
word :: proc() -> alicorn.Input_Modifiers {
	when ODIN_OS == .Darwin { return {alt=true} } else { return {control=true} }
}

@(test)
test_parity_application_is_offered_keys_before_a_focused_slider :: proc(t: ^testing.T) {
	app := App{app_takes={.Right}, value=5}
	h: Test_Handle(App)
	if !start(t, &app, &h) { return }
	defer finish(&app, &h)
	focus_node(t, &h, node(&h, "slider", .Slider))

	press(t, &h, .Right)
	testing.expect(t, app.key_count == 1 && app.value == 5, "a key the application takes must not move the slider")
	press(t, &h, .Left)
	testing.expect(t, app.key_count == 2 && app.value == 4, "a declined key still moves the slider")
}

@(test)
test_parity_physical_chords_map_to_commands :: proc(t: ^testing.T) {
	app: App
	h: Test_Handle(App)
	if !start(t, &app, &h) { return }
	defer finish(&app, &h)

	press(t, &h, .F2)
	press(t, &h, .O, primary())
	press(t, &h, .Digit_1)
	testing.expect(t, app.key_count == 3 && app.keys[0] == .Workspace_Rename &&
		app.keys[1] == .Open_Repository && app.keys[2] == .Command_1)
}

@(test)
test_parity_shift_return_in_a_field_stays_return :: proc(t: ^testing.T) {
	app: App
	h: Test_Handle(App)
	if !start(t, &app, &h) { return }
	defer finish(&app, &h)
	focus_node(t, &h, node(&h, "query", .Text_Field))

	press(t, &h, .Return, {shift=true})
	testing.expect(t, app.key_count == 1 && app.keys[0] == .Return && app.submits == 0)
	press(t, &h, .Return)
	testing.expect_value(t, app.submits, 1)
}

@(test)
test_parity_physical_chords_map_to_editing_intents :: proc(t: ^testing.T) {
	app: App
	h: Test_Handle(App)
	if !start(t, &app, &h) { return }
	defer finish(&app, &h)
	focus_node(t, &h, app.editor)

	press(t, &h, .A, primary())
	press(t, &h, .Left, word())
	press(t, &h, .Z, primary())
	testing.expect(t, app.text_key_count == 3 && app.text_keys[0] == .Select_All &&
		app.text_keys[1] == .Word_Left && app.text_keys[2] == .Undo)
}

@(test)
test_parity_control_tab_reaches_interaction_scopes :: proc(t: ^testing.T) {
	app := App{scope_keys={.Tab_Next}}
	h: Test_Handle(App)
	if !start(t, &app, &h) { return }
	defer finish(&app, &h)
	focus_node(t, &h, node(&h, "other", .Button))

	press(t, &h, .Tab, {control=true})
	testing.expect(t, app.scoped_keys == 1 && app.scoped_key == .Tab_Next && app.key_count == 0)
	testing.expect_value(t, alicorn.focused_node(h.runtime), node(&h, "other", .Button))
}

@(test)
test_parity_composition_keeps_editing_keys_from_the_application_target :: proc(t: ^testing.T) {
	app: App
	h: Test_Handle(App)
	if !start(t, &app, &h) { return }
	defer finish(&app, &h)
	focus_node(t, &h, app.editor)

	testing.expect_value(t, step(&h, Input{kind=.Text_Preedit, text="ab"}), Status.Ok)
	press(t, &h, .Backspace)
	testing.expect_value(t, app.text_key_count, 0)
}

@(test)
test_parity_escape_cancels_composition_before_the_application :: proc(t: ^testing.T) {
	app := App{app_takes={.Escape}, scope_keys={.Escape}}
	h: Test_Handle(App)
	if !start(t, &app, &h) { return }
	defer finish(&app, &h)
	focus_node(t, &h, app.editor)

	testing.expect_value(t, step(&h, Input{kind=.Text_Preedit, text="ab"}), Status.Ok)
	press(t, &h, .Escape)
	testing.expect(t, app.cancels == 1 && app.key_count == 0 && app.scoped_keys == 0)
}

@(test)
test_parity_focus_leaving_a_composition_cancels_it :: proc(t: ^testing.T) {
	app: App
	h: Test_Handle(App)
	if !start(t, &app, &h) { return }
	defer finish(&app, &h)
	focus_node(t, &h, app.editor)

	testing.expect_value(t, step(&h, Input{kind=.Text_Preedit, text="ab"}), Status.Ok)
	press(t, &h, .Tab)
	testing.expect(t, alicorn.focused_node(h.runtime) != app.editor && app.cancels == 1)
}

@(test)
test_parity_cancel_reaches_a_suspended_composition_owner :: proc(t: ^testing.T) {
	app: App
	h: Test_Handle(App)
	if !start(t, &app, &h) { return }
	defer finish(&app, &h)
	focus_node(t, &h, app.editor)

	testing.expect_value(t, step(&h, Input{kind=.Text_Preedit, text="ab"}), Status.Ok)
	testing.expect(t, alicorn.text_input_target_set_suspended(h.runtime, app.editor, true))
	testing.expect_value(t, refresh(&h), Status.Ok)
	testing.expect_value(t, app.cancels, 1)
}

@(test)
test_parity_a_suspended_field_is_not_text_focused :: proc(t: ^testing.T) {
	app: App
	h: Test_Handle(App)
	if !start(t, &app, &h) { return }
	defer finish(&app, &h)
	focus_node(t, &h, node(&h, "query", .Text_Field))

	testing.expect(t, alicorn.text_input_target_set_suspended(h.runtime, node(&h, "query", .Text_Field), true))
	press(t, &h, .F)
	testing.expect(t, app.key_count == 1 && app.keys[0] == .Fit_Selection)
}

@(test)
test_parity_preedit_character_selection_becomes_bytes :: proc(t: ^testing.T) {
	app: App
	h: Test_Handle(App)
	if !start(t, &app, &h) { return }
	defer finish(&app, &h)
	focus_node(t, &h, app.editor)

	testing.expect_value(t, step(&h, Input{
		kind=.Text_Preedit, text="かな", composition_start_char=1, composition_length_char=1,
	}), Status.Ok)
	testing.expect(t, app.preedit_start == 3 && app.preedit_end == 6)
}

@(test)
test_parity_empty_preedit_ends_a_field_composition :: proc(t: ^testing.T) {
	app: App
	h: Test_Handle(App)
	if !start(t, &app, &h) { return }
	defer finish(&app, &h)
	focus_node(t, &h, node(&h, "query", .Text_Field))

	testing.expect_value(t, step(&h, Input{kind=.Text_Preedit, text="ab"}), Status.Ok)
	testing.expect_value(t, step(&h, Input{kind=.Text_Preedit, text=""}), Status.Ok)
	field, found := alicorn.text_field_interaction(h.runtime, node(&h, "query", .Text_Field))
	testing.expect(t, found && !field.composition_active)
}

@(test)
test_parity_typed_text_reaches_a_scope_text_change :: proc(t: ^testing.T) {
	app: App
	h: Test_Handle(App)
	if !start(t, &app, &h) { return }
	defer finish(&app, &h)
	focus_node(t, &h, node(&h, "query", .Text_Field))

	testing.expect_value(t, step(&h, Input{kind=.Text_Commit, text="a"}), Status.Ok)
	testing.expect_value(t, app.scoped_changes, 1)
}

@(test)
test_parity_a_scope_is_not_offered_a_text_owners_key_twice :: proc(t: ^testing.T) {
	app := App{scope_keys={.Toggle, .Left}}
	h: Test_Handle(App)
	if !start(t, &app, &h) { return }
	defer finish(&app, &h)
	focus_node(t, &h, node(&h, "query", .Text_Field))

	press(t, &h, .Space)
	press(t, &h, .Left)
	testing.expect_value(t, app.scoped_keys, 0)
}

@(test)
test_parity_a_live_drag_owns_the_pointer :: proc(t: ^testing.T) {
	app: App
	h: Test_Handle(App)
	if !start(t, &app, &h) { return }
	defer finish(&app, &h)
	source := alicorn.layout_node_finalized_geometry(h.runtime, node(&h, "source", .Button)).bounds
	target := alicorn.layout_node_finalized_geometry(h.runtime, node(&h, "target", .Button)).bounds
	x, y := source.x+10, source.y+10

	send :: proc(t: ^testing.T, h: ^Test_Handle(App), kind: alicorn.Pointer_Kind, x, y: f32) {
		testing.expect_value(t, step(h, Input{kind=.Pointer, pointer={
			kind=kind, x=x, y=y, button=alicorn.POINTER_BUTTON_PRIMARY,
		}}), Status.Ok)
	}
	send(t, &h, .Down, x, y)
	send(t, &h, .Move, target.x+10, target.y+10)
	testing.expect(t, app.drags > 0, "on_drag should receive the drag")
	before := app.pointers
	send(t, &h, .Move, target.x+14, target.y+12)
	testing.expect_value(t, app.pointers, before)
	send(t, &h, .Up, target.x+14, target.y+12)
}

@(test)
test_parity_click_reports_one_click_and_no_invented_key :: proc(t: ^testing.T) {
	app: App
	h: Test_Handle(App)
	if !start(t, &app, &h) { return }
	defer finish(&app, &h)

	testing.expect_value(t, click_at(&h, 470, 470), Status.Ok)
	testing.expect(t, app.pointers == 2 && app.click_count == 1 && !app.pointer_had_key)
}
