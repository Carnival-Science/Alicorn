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
	result := find(handle, Query{role=.Button, name=name, match_role=true, match_name=true})
	defer destroy_find_result(&result)
	return result.match == .Unique
}

@(private="file")
choose :: proc(t: ^testing.T, handle: ^Test_Handle(Edit_App), name: string) {
	result := find(handle, Query{role=.Button, name=name, match_role=true, match_name=true})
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
	handle, status = open(app, edit_render, on_text_change=edit_change, render_overlays=menu_overlays, on_pointer=menu_pointer)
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
		item := find(&handle, Query{role=.Button, name=name, match_role=true, match_name=true})
		testing.expectf(t, item.match == .Unique && rt.nodes[item.element.visual_node].disabled, "%s should be disabled", name)
		destroy_find_result(&item)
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
