package testui

// Every control result that a description reads can change state which the same
// description has already shown. The heading here is described before the
// controls, so each case fails unless the host describes once more without the
// application asking.

import "core:fmt"
import "core:testing"
import alicorn "alicorn:runtime"
import ui "alicorn:ui"

@(private="file") RESULT_ACTION :: alicorn.Action_ID(7)

@(private="file")
App :: struct {
	value: int,
	choice: u64,
	picker, menu: alicorn.Node_ID,
}

@(private="file")
render :: proc(app: ^App, ctx: ^ui.UI) {
	ui.text(ctx, fmt.tprintf("value %d choice %d", app.value, app.choice), key="heading")
	options := [?]alicorn.Select_Option{{key=1, label="One"}, {key=2, label="Two"}}
	if result := ui.select(ctx, "Choice", options[:], app.choice, "choice"); result.changed { app.choice = result.selected_key }
	app.menu, _ = alicorn.button_begin(ctx, "Menu", key=alicorn.key_string("menu"))
	alicorn.button_end(ctx)
	app.picker, _ = alicorn.button_begin(ctx, "Picker", key=alicorn.key_string("picker"))
	_ = ui.interaction_scope(ctx, app.picker, app, {keys={.Down, .Up}, semantic_actions={.Increment}})
	for {
		event, found := ui.interaction_event_next(ctx, app.picker)
		if !found { break }
		if event.kind == .Key { app.value += 1 }
	}
	for {
		_, found := ui.interaction_semantic_action_next(ctx, app.picker)
		if !found { break }
		app.value += 10
	}
	alicorn.button_end(ctx)
}

@(private="file")
render_overlays :: proc(app: ^App, ctx: ^ui.UI) {
	if scope, ok := ui.context_menu_begin(ctx, "context"); ok {
		ui.context_menu_item(ctx, RESULT_ACTION, "Add a hundred")
		if ui.context_menu_end(ctx, scope) == RESULT_ACTION { app.value += 100 }
	}
}

@(private="file")
open_app :: proc(t: ^testing.T, app: ^App) -> (h: Test_Handle(App), ok: bool) {
	app.choice = 1
	status: Status
	h, status = open_host(app, render, width=360, height=360, render_overlays=render_overlays, check_stale=true)
	return h, testing.expect_value(t, status, Status.Ok)
}

@(private="file")
expect_step :: proc(t: ^testing.T, h: ^Test_Handle(App), input: Input, heading: string) {
	status := step(h, input)
	testing.expectf(t, status == .Ok, "%v: %s", status, last_turn_diagnostic(h))
	testing.expectf(t, expect_text(h, heading).ok, "the screen should show %q", heading)
}

@(test)
test_a_scoped_key_updates_content_described_before_its_owner :: proc(t: ^testing.T) {
	app: App
	h, ok := open_app(t, &app)
	defer close(&h)
	if !ok || !testing.expect(t, alicorn.focus(h.runtime, app.picker)) { return }
	testing.expect_value(t, refresh(&h), Status.Ok)
	expect_step(t, &h, {kind=.Key, key=.Down}, "value 1 choice 1")
	// One description reads the key and one corrects the heading.
	testing.expect_value(t, last_turn(&h).descriptions, 2)
}

@(test)
test_a_scoped_semantic_action_updates_content_described_before_its_owner :: proc(t: ^testing.T) {
	app: App
	h, ok := open_app(t, &app)
	defer close(&h)
	if !ok { return }
	picker := find(&h, Query{role=.Button, name="Picker", match_role=true, match_name=true})
	defer destroy_find_result(&picker)
	expect_step(t, &h, {kind=.Semantic_Action, semantic_id=picker.element.semantic_id, semantic_action=.Increment}, "value 10 choice 1")
}

@(test)
test_a_select_choice_updates_content_described_before_it :: proc(t: ^testing.T) {
	app: App
	h, ok := open_app(t, &app)
	defer close(&h)
	if !ok { return }
	trigger := find(&h, Query{name="Choice", match_name=true})
	defer destroy_find_result(&trigger)
	if !testing.expect(t, click(&h, &trigger.element) == .Ok, last_turn_diagnostic(&h)) { return }
	testing.expect_value(t, step(&h, Input{kind=.Key, key=.Down}), Status.Ok)
	expect_step(t, &h, {kind=.Key, key=.Return}, "value 0 choice 2")
}

@(test)
test_a_context_menu_action_updates_content_described_before_it :: proc(t: ^testing.T) {
	app: App
	h, ok := open_app(t, &app)
	defer close(&h)
	if !ok { return }
	testing.expect(t, alicorn.context_menu_open(h.runtime, {20, 20, 1, 1}, app.menu))
	testing.expect(t, refresh(&h) == .Ok, last_turn_diagnostic(&h))
	testing.expect_value(t, step(&h, Input{kind=.Key, key=.Down}), Status.Ok)
	expect_step(t, &h, {kind=.Key, key=.Return}, "value 100 choice 1")
}
