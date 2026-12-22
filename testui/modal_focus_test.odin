#+build !js
package testui

import "core:testing"
import alicorn "alicorn:runtime"
import ui "alicorn:ui"

// Modal focus through the public ui.* API: opened and closed from inside a
// description, with the field nominated by position rather than by node.
@(private="file")
App :: struct {
	open: bool,
	confirmed: int,
	query: ui.Text_Buffer,
}

@(private="file")
render :: proc(app: ^App, ctx: ^ui.UI) {
	if ui.column(ctx, padding=12, gap=8) {
		_ = ui.button(ctx, "Before", key="before", width=120, height=32)
		if ui.button(ctx, "Open", key="open", width=120, height=32) { app.open = true }
	}
}

@(private="file")
render_overlays :: proc(app: ^App, ctx: ^ui.UI) {
	if !app.open { return }
	modal, ok := ui.modal_begin(ctx, "finder", ui.layout_style(.Column, align=.Center))
	if !ok { return }
	defer ui.modal_end(ctx, modal)
	_ = ui.interaction_scope(ctx, ui.current_container(ctx), app, {keys={.Escape}, modal=true})
	for {
		event, found := ui.interaction_event_next(ctx, ui.current_container(ctx))
		if !found { break }
		if event.kind == .Key && event.key == .Escape {
			app.open = false
			// The overlay is already in this description.
			ui.invalidate(ctx)
		}
	}
	if ui.panel(ctx, width=300, padding=12, gap=8) {
		if ui.button(ctx, "Close", key="close", width=120, height=32) { app.open = false }
		_ = ui.text_field(ctx, "Find a file", &app.query, key="query")
		_ = ui.initial_focus(ctx)
		if ui.button(ctx, "Confirm", key="confirm", width=120, height=32) {
			app.confirmed += 1
			app.open = false
		}
	}
}

@(test)
test_modal_focus_keyboard_round_trip :: proc(t: ^testing.T) {
	app: App
	app.query, _ = ui.text_buffer("")
	defer ui.text_buffer_destroy(&app.query)
	h, status := open(&app, render, width=480, height=360, render_overlays=render_overlays, check_stale=true)
	if !testing.expect_value(t, status, Status.Ok) { return }
	defer close(&h)
	opener, opener_found := alicorn.node_by_key(h.runtime, "open", .Button)
	if !testing.expect(t, opener_found && alicorn.focus(h.runtime, opener)) { return }
	focused_is :: proc(h: ^Test_Handle(App), key: string, kind: alicorn.Node_Kind) -> bool {
		id, found := alicorn.node_by_key(h.runtime, key, kind)
		return found && alicorn.focused_node(h.runtime) == id
	}
	press :: proc(h: ^Test_Handle(App), t: ^testing.T, key: Key, shift := false, loc := #caller_location) {
		input := Input{kind=.Key, key=key}
		input.modifiers.shift = shift
		status := step(h, input)
		testing.expectf(t, status == .Ok, "%v: %s", status, last_turn_diagnostic(h), loc=loc)
	}

	press(&h, t, .Return)
	field := alicorn.focused_node(h.runtime)
	info, _ := alicorn.node_info(h.runtime, field)
	testing.expect(t, app.open && info.kind == .Text_Field, "the nominated field should have focus as soon as the modal opens")
	testing.expect_value(t, step(&h, Input{kind=.Text_Commit, text="ab"}), Status.Ok)
	testing.expect_value(t, app.query.text, "ab")

	press(&h, t, .Tab)
	testing.expect(t, focused_is(&h, "confirm", .Button), "Tab should move on from the field")
	press(&h, t, .Tab)
	testing.expect(t, focused_is(&h, "close", .Button), "Tab should wrap inside the modal")
	press(&h, t, .Tab, shift=true)
	testing.expect(t, focused_is(&h, "confirm", .Button), "Shift+Tab should wrap back")

	press(&h, t, .Escape)
	testing.expect(t, !app.open && focused_is(&h, "open", .Button), "Escape should return focus to the opener")

	press(&h, t, .Return)
	testing.expect(t, alicorn.focused_node(h.runtime) == field, "reopening should focus the field again")
	press(&h, t, .Tab)
	press(&h, t, .Return)
	testing.expect(t, app.confirmed == 1 && !app.open && focused_is(&h, "open", .Button),
		"Enter should activate once and return focus to the opener")
}
