#+build !js
package testui

import "core:testing"
import alicorn "alicorn:runtime"
import ui "alicorn:ui"

// A dialog that takes Enter and Space as commands, the way a picker does.
@(private="file")
App :: struct {
	open, modal: bool,
	pressed, scoped_return, scoped_toggle: int,
	query: ui.Text_Buffer,
}

@(private="file")
render :: proc(app: ^App, ctx: ^ui.UI) {
	if ui.column(ctx, padding=12, gap=8) {
		if ui.button(ctx, "Open", key="open", width=120, height=32) { app.open = true }
	}
}

@(private="file")
render_overlays :: proc(app: ^App, ctx: ^ui.UI) {
	if !app.open { return }
	modal, ok := ui.modal_begin(ctx, "picker", ui.layout_style(.Column, align=.Center))
	if !ok { return }
	defer ui.modal_end(ctx, modal)
	owner := ui.current_container(ctx)
	_ = ui.interaction_scope(ctx, owner, app, {keys={.Return, .Toggle}, text_preempt_keys={.Return}, modal=app.modal})
	for {
		event, found := ui.interaction_event_next(ctx, owner)
		if !found { break }
		if event.kind != .Key { continue }
		if event.key == .Return { app.scoped_return += 1 }
		if event.key == .Toggle { app.scoped_toggle += 1 }
	}
	if ui.panel(ctx, width=300, padding=12, gap=8) {
		_ = ui.text_field(ctx, "Find a file", &app.query, key="query")
		_ = ui.initial_focus(ctx)
		if ui.button(ctx, "Done", key="done", width=120, height=32) { app.pressed += 1 }
	}
}

@(private="file")
press :: proc(h: ^Test_Handle(App), t: ^testing.T, key: Key, repeat := false, loc := #caller_location) {
	status := step(h, Input{kind=.Key, key=key, repeat=repeat})
	testing.expectf(t, status == .Ok, "%v: %s", status, last_turn_diagnostic(h), loc=loc)
}

@(private="file")
focus_button :: proc(h: ^Test_Handle(App), key: string) -> bool {
	id, found := alicorn.node_by_key(h.runtime, key, .Button)
	return found && alicorn.focus(h.runtime, id)
}

@(private="file")
open_dialog :: proc(app: ^App, h: ^Test_Handle(App), t: ^testing.T, modal := true) -> bool {
	app.modal = modal
	app.query, _ = ui.text_buffer("")
	status: Status
	h^, status = open_host(app, render, width=480, height=360, render_overlays=render_overlays, check_stale=true)
	if !testing.expect_value(t, status, Status.Ok) || !testing.expect(t, focus_button(h, "open")) { return false }
	press(h, t, .Return)
	return testing.expect(t, app.open)
}

@(test)
test_focused_button_answers_before_a_modal_key_scope :: proc(t: ^testing.T) {
	app: App
	h: Test_Handle(App)
	defer ui.text_buffer_destroy(&app.query)
	if !open_dialog(&app, &h, t) { return }
	defer close(&h)

	press(&h, t, .Return)
	testing.expect(t, app.scoped_return == 1 && app.pressed == 0, "Enter in the field should reach the scope")

	testing.expect(t, focus_button(&h, "done"))
	press(&h, t, .Return)
	press(&h, t, .Space)
	testing.expect_value(t, app.pressed, 2)
	testing.expect(t, app.scoped_return == 1 && app.scoped_toggle == 0, "the scope should not also receive the button's keys")
}

@(test)
test_component_scope_keeps_keys_from_the_buttons_it_contains :: proc(t: ^testing.T) {
	app: App
	h: Test_Handle(App)
	defer ui.text_buffer_destroy(&app.query)
	if !open_dialog(&app, &h, t, modal=false) { return }
	defer close(&h)

	testing.expect(t, focus_button(&h, "done"))
	press(&h, t, .Return)
	testing.expect(t, app.scoped_return == 1 && app.pressed == 0, "a scope that is not modal owns its contents")
}

@(test)
test_held_keys_do_not_activate_again :: proc(t: ^testing.T) {
	app: App
	h: Test_Handle(App)
	defer ui.text_buffer_destroy(&app.query)
	if !open_dialog(&app, &h, t) { return }
	defer close(&h)

	// The key that opened the dialog is still down, with focus now in its field.
	press(&h, t, .Return, repeat=true)
	testing.expect(t, app.scoped_return == 0 && app.open, "a held Enter should not accept what it opened")

	testing.expect(t, focus_button(&h, "done"))
	press(&h, t, .Return, repeat=true)
	press(&h, t, .Space, repeat=true)
	testing.expect(t, app.pressed == 0 && app.scoped_return == 0 && app.scoped_toggle == 0, "repeats should press nothing")
	press(&h, t, .Return)
	testing.expect_value(t, app.pressed, 1)
}

@(test)
test_held_key_does_not_choose_from_a_transient_overlay :: proc(t: ^testing.T) {
	rt := alicorn.new_runtime(alicorn.Rect{0, 0, 320, 240})
	defer alicorn.destroy_runtime(&rt)
	// With no menu or listbox open a repeat is left for ordinary routing.
	testing.expect(t, !alicorn.application_dispatch_overlay_key(&rt, .Activate, repeat=true))
}

// An application that claims every Enter and Space it is offered.
@(private="file")
Greedy :: struct { pressed, claimed: int, dialog: bool }

@(private="file")
render_greedy :: proc(app: ^Greedy, ctx: ^ui.UI) {
	if ui.column(ctx, padding=12, gap=8) {
		if ui.button(ctx, "Play", key="play", width=120, height=32) { app.pressed += 1 }
	}
}

@(private="file")
render_greedy_dialog :: proc(app: ^Greedy, ctx: ^ui.UI) {
	if !app.dialog { return }
	modal, ok := ui.modal_begin(ctx, "greedy", ui.layout_style(.Column, align=.Center))
	if !ok { return }
	defer ui.modal_end(ctx, modal)
	if ui.button(ctx, "Cancel", key="cancel", width=120, height=32) { app.pressed += 1 }
}

@(private="file")
greedy_key :: proc(data: rawptr, rt: ^alicorn.Runtime, key: alicorn.Application_Key) -> bool {
	app := cast(^Greedy)data
	if key != .Return && key != .Toggle { return false }
	app.claimed += 1
	return true
}

@(test)
test_keyboard_focused_button_answers_before_the_application :: proc(t: ^testing.T) {
	app: Greedy
	h, status := open_host(&app, render_greedy, width=480, height=360, on_key=greedy_key, check_stale=true)
	if !testing.expect_value(t, status, Status.Ok) { return }
	defer close(&h)

	// Focused without the keyboard, as after a click: shortcuts still work.
	play, found := alicorn.node_by_key(h.runtime, "play", .Button)
	if !testing.expect(t, found && alicorn.focus(h.runtime, play)) { return }
	testing.expect_value(t, step(&h, Input{kind=.Key, key=.Space}), Status.Ok)
	testing.expect(t, app.claimed == 1 && app.pressed == 0, "a button without a focus ring should leave Space to the application")

	testing.expect_value(t, step(&h, Input{kind=.Key, key=.Tab}), Status.Ok)
	testing.expect_value(t, step(&h, Input{kind=.Key, key=.Space}), Status.Ok)
	testing.expect_value(t, step(&h, Input{kind=.Key, key=.Return}), Status.Ok)
	testing.expect_value(t, app.pressed, 2)
	testing.expect_value(t, app.claimed, 1)
}

@(test)
test_dialog_button_answers_before_the_application :: proc(t: ^testing.T) {
	app: Greedy
	app.dialog = true
	h, status := open_host(&app, render_greedy, width=480, height=360, render_overlays=render_greedy_dialog, on_key=greedy_key, check_stale=true)
	if !testing.expect_value(t, status, Status.Ok) { return }
	defer close(&h)

	testing.expect_value(t, step(&h, Input{kind=.Key, key=.Return}), Status.Ok)
	testing.expect_value(t, step(&h, Input{kind=.Key, key=.Space}), Status.Ok)
	testing.expect_value(t, app.pressed, 2)
	testing.expect_value(t, app.claimed, 0)
}
