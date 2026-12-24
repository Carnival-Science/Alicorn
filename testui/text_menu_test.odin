package testui

import "core:strings"
import "core:testing"
import alicorn "alicorn:runtime"

// The default Text_Field editing menu: when it opens, what yields to it, and
// that its items edit through the application-owned value.

@(private="file")
APP_MENU_ACTION :: alicorn.Action_ID(77)

@(private="file")
menu_overlays :: proc(app: ^Edit_App, ui: ^alicorn.UI) {
	if app.own_menu && alicorn.context_menu_begin(ui, alicorn.key_string("app-menu")) {
		alicorn.context_menu_item(ui, APP_MENU_ACTION, "Application item")
		_ = alicorn.context_menu_end(ui)
	}
}

@(private="file")
menu_pointer :: proc(state: rawptr, rt: ^alicorn.Runtime, event: alicorn.Pointer_Event, target: alicorn.Node_ID) {
	app := cast(^Edit_App)state
	if app.own_menu && event.kind == .Down && event.button == alicorn.POINTER_BUTTON_SECONDARY {
		_ = alicorn.context_menu_open(rt, alicorn.Rect{event.x, event.y, 0, 0})
	}
}

@(private="file")
secondary :: proc(handle: ^Test_Handle(Edit_App), app: ^Edit_App, x_offset: f32) {
	bounds := alicorn.layout_node_finalized_geometry(handle.runtime, app.field).bounds
	_ = click_at(handle, bounds.x+x_offset, bounds.y+bounds.h/2, alicorn.POINTER_BUTTON_SECONDARY)
}

@(private="file")
has_item :: proc(handle: ^Test_Handle(Edit_App), name: string) -> bool {
	result := find(handle, Query{role=.Menu_Item, name=name, match_role=true, match_name=true})
	defer destroy_find_result(&result)
	return result.match == .Unique
}

@(private="file")
choose :: proc(t: ^testing.T, handle: ^Test_Handle(Edit_App), name: string) {
	result := find(handle, Query{role=.Menu_Item, name=name, match_role=true, match_name=true})
	defer destroy_find_result(&result)
	if testing.expectf(t, result.match == .Unique, "menu item %s", name) {
		_ = click(handle, &result.element)
	}
}

@(private="file")
menu_open :: proc(t: ^testing.T, app: ^Edit_App, fake: ^Fake_Clipboard, value: string) -> (handle: Test_Handle(Edit_App), ok: bool) {
	app.value = strings.clone(value)
	fake.contents = strings.clone("")
	status: Status
	handle, status = open_host(app, edit_render, on_text_change=edit_change, render_overlays=menu_overlays, on_pointer=menu_pointer)
	if !testing.expect(t, status == .Ok) { return {}, false }
	alicorn.text_field_clipboard_bind(handle.runtime,
		{data=fake, read_text=fake_read, write_text=fake_write}, rawptr(app), fake_sink)
	return handle, true
}

@(test)
test_text_menu_offers_editing_commands :: proc(t: ^testing.T) {
	app: Edit_App
	fake: Fake_Clipboard
	handle, ok := menu_open(t, &app, &fake, "alpha beta")
	if !ok { return }
	defer edit_close(&handle, &app, &fake)
	rt := handle.runtime

	secondary(&handle, &app, 4)
	testing.expect(t, alicorn.text_menu_is_open(rt))
	menu := find(&handle, Query{role=.Menu, match_role=true})
	if !testing.expect(t, menu.match == .Unique, "the text editing popup publishes a Menu collection") { return }
	testing.expect(t, menu.element.is_collection && menu.element.logical_count == 7 &&
		alicorn.semantic_actions_has(menu.element.actions, .Dismiss),
		"the text editing menu publishes seven command rows and dismiss")
	menu_id := menu.element.semantic_id
	destroy_find_result(&menu)
	menu_names := []string{"Undo", "Redo", "Cut", "Copy", "Paste", "Delete", "Select All"}
	for name, index in menu_names {
		item := find(&handle, Query{role=.Menu_Item, name=name, match_role=true, match_name=true})
		if testing.expectf(t, item.match == .Unique, "semantic menu item %s", name) {
			enabled := name == "Paste" || name == "Select All"
			testing.expectf(t, item.element.parent_semantic_id == menu_id, "%s parent is menu", name)
			testing.expectf(t, item.element.collection_id == menu_id, "%s collection is menu", name)
			testing.expectf(t, item.element.position_in_set == u64(index), "%s position is %d", name, index)
			testing.expectf(t, item.element.size_of_set == 7, "%s set size is 7", name)
			testing.expectf(t, alicorn.semantic_actions_has(item.element.actions, .Press) == enabled,
				"%s activation matches enabled state", name)
			testing.expectf(t, alicorn.semantic_states_has(item.element.states, .Disabled) == !enabled,
				"%s disabled semantic state matches availability", name)
		}
		destroy_find_result(&item)
	}
	for name in ([]string{"Undo", "Redo", "Cut", "Copy", "Paste", "Delete", "Select All"}) {
		testing.expectf(t, has_item(&handle, name), "item %s", name)
	}
	choose(t, &handle, "Select All")
	testing.expect(t, !alicorn.context_menu_is_open(rt), "choosing closes the menu")
	testing.expect(t, alicorn.focused_node(rt) == app.field, "focus returns to the field")

	// A secondary press inside the selection keeps it.
	secondary(&handle, &app, 20)
	choose(t, &handle, "Cut")
	testing.expect_value(t, app.value, "")
	testing.expect_value(t, fake.contents, "alpha beta")
	testing.expect_value(t, app.changes, 1)

	secondary(&handle, &app, 4)
	choose(t, &handle, "Paste")
	testing.expect_value(t, app.value, "alpha beta")
	secondary(&handle, &app, 4)
	choose(t, &handle, "Undo")
	testing.expect_value(t, app.value, "")
	secondary(&handle, &app, 4)
	choose(t, &handle, "Redo")
	testing.expect_value(t, app.value, "alpha beta")
	testing.expect_value(t, app.changes, 4)

	press(t, &handle, .Select_All)
	secondary(&handle, &app, 4)
	choose(t, &handle, "Delete")
	testing.expect_value(t, app.value, "")
}

@(test)
test_text_menu_places_the_caret_and_disables_what_cannot_run :: proc(t: ^testing.T) {
	app: Edit_App
	fake: Fake_Clipboard
	handle, ok := menu_open(t, &app, &fake, "alpha beta")
	if !ok { return }
	defer edit_close(&handle, &app, &fake)
	rt := handle.runtime

	testing.expect(t, alicorn.focus(rt, app.field))
	select_bytes(&handle, &app, 6, 10)
	secondary(&handle, &app, 2) // outside the selection
	node := rt.nodes[app.field]
	testing.expect(t, node.selection_anchor.byte == node.selection_focus.byte && node.caret.byte <= 1)
	for name in ([]string{"Undo", "Redo", "Cut", "Copy", "Delete"}) {
		item := find(&handle, Query{role=.Menu_Item, name=name, match_role=true, match_name=true})
		testing.expectf(t, item.match == .Unique && rt.nodes[item.element.visual_node].disabled, "%s should be disabled", name)
		destroy_find_result(&item)
		semantic_item := find(&handle, Query{role=.Menu_Item, name=name, match_role=true, match_name=true})
		testing.expectf(t, semantic_item.match == .Unique &&
			alicorn.semantic_states_has(semantic_item.element.states, .Disabled) &&
			!alicorn.semantic_actions_has(semantic_item.element.actions, .Press),
			"%s should publish disabled menu-item semantics", name)
		destroy_find_result(&semantic_item)
	}
	press(t, &handle, .Escape)
	testing.expect(t, !alicorn.context_menu_is_open(rt) && alicorn.focused_node(rt) == app.field)
	testing.expect_value(t, app.value, "alpha beta")
}

@(test)
test_text_menu_keyboard_invocation_and_navigation :: proc(t: ^testing.T) {
	app: Edit_App
	fake: Fake_Clipboard
	handle, ok := menu_open(t, &app, &fake, "abc")
	if !ok { return }
	defer edit_close(&handle, &app, &fake)
	rt := handle.runtime

	testing.expect(t, alicorn.focus(rt, app.field))
	press(t, &handle, .Context_Menu)
	testing.expect(t, alicorn.text_menu_is_open(rt))
	// The first enabled item has focus; End reaches Select All.
	press(t, &handle, .End)
	press(t, &handle, .Return)
	node := rt.nodes[app.field]
	testing.expect(t, !alicorn.context_menu_is_open(rt) && node.selection_anchor.byte == 0 && node.selection_focus.byte == 3)
}

@(test)
test_text_menu_yields_to_the_application :: proc(t: ^testing.T) {
	app := Edit_App{own_menu=true}
	fake: Fake_Clipboard
	handle, ok := menu_open(t, &app, &fake, "abc")
	if !ok { return }
	defer edit_close(&handle, &app, &fake)
	rt := handle.runtime

	secondary(&handle, &app, 4)
	testing.expect(t, alicorn.context_menu_is_open(rt) && !alicorn.text_menu_is_open(rt))
	testing.expect(t, has_item(&handle, "Application item") && !has_item(&handle, "Paste"))
	press(t, &handle, .Escape)

	// Suppressed, and no application menu: nothing opens.
	app.own_menu = false
	app.suppress = true
	alicorn.invalidate_root(rt, "suppress the default menu")
	_ = step(&handle, Input{kind=.Key, key=.Left})
	secondary(&handle, &app, 4)
	testing.expect(t, !alicorn.context_menu_is_open(rt))
	press(t, &handle, .Context_Menu)
	testing.expect(t, !alicorn.context_menu_is_open(rt))
}

@(test)
test_text_menu_defers_to_composition :: proc(t: ^testing.T) {
	app: Edit_App
	fake: Fake_Clipboard
	handle, ok := menu_open(t, &app, &fake, "abc")
	if !ok { return }
	defer edit_close(&handle, &app, &fake)

	testing.expect(t, alicorn.focus(handle.runtime, app.field))
	_ = step(&handle, Input{kind=.Text_Preedit, text="に", composition_length_char=1})
	press(t, &handle, .Context_Menu)
	testing.expect(t, !alicorn.context_menu_is_open(handle.runtime))
}

// The menu's rows are Custom buttons, which paint nothing themselves; their
// hover and pressed washes are visual parts shown by the owner's state.
@(private="file")
row_wash :: proc(handle: ^Test_Handle(Edit_App), row: alicorn.Rect, role: alicorn.Style_Color_Role, alpha: f32) -> bool {
	rt := handle.runtime
	want := alicorn.style_environment_color(rt, rt.nodes[handle.runtime.focused].style_environment, role)
	for command in rt.display {
		color, ok := alicorn.paint_surface_color(command)
		if !ok || command.bounds.w != row.w || command.bounds.h != row.h || command.bounds.x != row.x || command.bounds.y != row.y { continue }
		if color.a > alpha-0.01 && color.a < alpha+0.01 && color.r == want.r && color.g == want.g && color.b == want.b { return true }
	}
	return false
}

@(private="file")
row_bounds :: proc(t: ^testing.T, handle: ^Test_Handle(Edit_App), name: string) -> (bounds: alicorn.Rect, ok: bool) {
	result := find(handle, Query{role=.Menu_Item, name=name, match_role=true, match_name=true})
	defer destroy_find_result(&result)
	if !testing.expectf(t, result.match == .Unique, "menu item %s", name) { return {}, false }
	return handle.runtime.nodes[result.element.visual_node].bounds, true
}

@(private="file")
present :: proc(handle: ^Test_Handle(Edit_App)) {
	// Input may have asked for a description (a press moves focus to the row,
	// which gives it the keyboard-active wash); complete it, then the paint.
	_ = describe_once(handle)
	ui, ready := alicorn.begin_presentation_frame(handle.runtime)
	if ready { alicorn.end_presentation_frame(&ui) }
}

@(test)
test_text_menu_rows_show_hover_and_pressed_washes_and_disabled_rows_stay_inert :: proc(t: ^testing.T) {
	app: Edit_App
	fake: Fake_Clipboard
	handle, ok := menu_open(t, &app, &fake, "alpha beta")
	if !ok { return }
	defer edit_close(&handle, &app, &fake)
	rt := handle.runtime
	secondary(&handle, &app, 4)
	testing.expect(t, alicorn.text_menu_is_open(rt))

	select_all, found := row_bounds(t, &handle, "Select All")
	cut, found_cut := row_bounds(t, &handle, "Cut")
	if !found || !found_cut { return }
	present(&handle)
	testing.expect(t, !row_wash(&handle, select_all, .Accent_Hover, 0.22), "no hover wash before the pointer arrives")

	_ = alicorn.process_pointer(rt, alicorn.Pointer_Event{kind=.Move, x=select_all.x+20, y=select_all.y+select_all.h/2, timestamp_ns=1})
	present(&handle)
	testing.expect(t, row_wash(&handle, select_all, .Accent_Hover, 0.22), "an enabled row washes on hover")

	_ = alicorn.process_pointer(rt, alicorn.Pointer_Event{kind=.Down, button=alicorn.POINTER_BUTTON_PRIMARY, x=select_all.x+20, y=select_all.y+select_all.h/2, timestamp_ns=2})
	present(&handle)
	testing.expect(t, row_wash(&handle, select_all, .Accent_Pressed, 0.58), "a pressed row shows the pressed colour")
	_ = alicorn.process_pointer(rt, alicorn.Pointer_Event{kind=.Cancel, x=0, y=0, timestamp_ns=3})

	// Cut is disabled (nothing selected): hovering it changes nothing.
	_ = alicorn.process_pointer(rt, alicorn.Pointer_Event{kind=.Move, x=cut.x+20, y=cut.y+cut.h/2, timestamp_ns=4})
	present(&handle)
	testing.expect(t, !row_wash(&handle, cut, .Accent_Hover, 0.22), "a disabled row stays inert under the pointer")
}

// The highlighted row is described from keyboard focus, so moving focus must
// describe the menu again, in the editing menu and in an application's own.
@(test)
test_menu_highlight_follows_the_keyboard :: proc(t: ^testing.T) {
	for own_menu in ([2]bool{false, true}) {
		app: Edit_App
		fake: Fake_Clipboard
		handle, ok := menu_open(t, &app, &fake, "alpha beta")
		if !ok { return }
		defer edit_close(&handle, &app, &fake)
		app.own_menu = own_menu
		secondary(&handle, &app, 4)
		for key in ([3]Key{.End, .Up, .Home}) {
			focused := alicorn.focused_node(handle.runtime)
			node, found := handle.runtime.nodes[focused]
			testing.expectf(t, found && node.selected, "own_menu=%t: the focused row is highlighted before %v", own_menu, key)
			testing.expectf(t, check_stale(&handle) == .Ok, "own_menu=%t before %v: %s", own_menu, key, stale_text(&handle))
			press(t, &handle, key)
		}
	}
}
