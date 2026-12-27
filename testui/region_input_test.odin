package testui

import "core:fmt"
import "core:testing"
import alicorn "alicorn:runtime"
import ui "alicorn:ui"

// A region that is reused does not describe its controls, so it must be
// described when one of them has input waiting. These tests keep every control
// inside a region whose revision only its own handler advances.

@(private="file")
Kind :: enum { Button, Icon_Button, Checkbox, Slider, Field, Select, Scope, Disabled }

@(private="file")
CHOICES := [3]alicorn.Select_Option{{key=1, label="One"}, {key=2, label="Two"}, {key=3, label="Three"}}

@(private="file")
App :: struct {
	kind:            Kind,
	outer, inner, other: u64,
	nested:          bool,
	forget_revision: bool,
	count:           int,
	checked:         bool,
	value:           f32,
	field:           ui.Text_Buffer,
	submitted:       int,
	choice:          u64,
	keys, pointers, adjusted: int,
	// Descriptions of each region's content.
	outer_runs, inner_runs, other_runs: int,
}

@(private="file")
changed :: proc(app: ^App) {
	if app.forget_revision { return }
	app.inner += 1
	if app.nested { app.outer += 1 }
}

@(private="file")
control :: proc(app: ^App, ctx: ^ui.UI) {
	app.inner_runs += 1
	switch app.kind {
	case .Button:
		if ui.button(ctx, "Act", key="act") { app.count += 1; changed(app) }
		ui.text(ctx, fmt.tprintf("count %d", app.count), key="count")
	case .Icon_Button:
		if ui.icon_button(ctx, "Act", .Chevron_Down, key="act") { app.count += 1; changed(app) }
	case .Checkbox:
		if ui.checkbox(ctx, "Act", &app.checked, key="act") { changed(app) }
	case .Slider:
		if ui.slider_f32(ctx, "Act", &app.value, 0, 100, step=1, key="act", width=200) { changed(app) }
	case .Field:
		response := ui.text_field(ctx, "Act", &app.field, key="act", width=200)
		if response.submitted { app.submitted += 1 }
		if response.changed || response.submitted { changed(app) }
	case .Select:
		result := alicorn.select_control(ctx, alicorn.key_string("act"), "Act", CHOICES[:], app.choice)
		if result.changed { app.choice = result.selected_key; changed(app) }
	case .Scope:
		owner, _ := alicorn.button_begin(ctx, "Act", key=alicorn.key_string("act"),
			style=ui.layout_style(.Column, width=60, height=40), presentation=.Custom)
		if owner == 0 { return }
		defer alicorn.button_end(ctx)
		_ = ui.interaction_scope(ctx, owner, rawptr(app), ui.Interaction_Scope_Options{
			keys={.Left, .Right}, pointers={.Primary_Down}, semantic_actions={.Increment, .Decrement, .Set_Value},
		})
		for {
			event, found := ui.interaction_event_next(ctx, owner)
			if !found { break }
			if event.kind == .Key { app.keys += 1 } else { app.pointers += 1 }
			changed(app)
		}
		for {
			_, found := ui.interaction_semantic_action_next(ctx, owner)
			if !found { break }
			app.adjusted += 1
			changed(app)
		}
		_ = alicorn.semantic_description(ctx, .Slider, "Act", actions={.Focus})
	case .Disabled:
		if alicorn.button(ctx, "Act", key=alicorn.key_string("act"), state={disabled=true}) { app.count += 1; changed(app) }
	}
}

@(private="file")
control_region :: proc(app: ^App, ctx: ^ui.UI) {
	id, reused := alicorn.region_begin(ctx, "inner", app.inner)
	if id != 0 && !reused { control(app, ctx) }
	alicorn.region_end(ctx, id, reused, 0)
}

@(private="file")
render :: proc(app: ^App, ctx: ^ui.UI) {
	if ui.column(ctx, key="root", padding=16, gap=8) {
		if app.nested {
			id, reused := alicorn.region_begin(ctx, "outer", app.outer)
			if id != 0 && !reused { app.outer_runs += 1; control_region(app, ctx) }
			alicorn.region_end(ctx, id, reused, 0)
		} else {
			control_region(app, ctx)
		}
		id, reused := alicorn.region_begin(ctx, "other", app.other)
		if id != 0 && !reused { app.other_runs += 1; _ = ui.button(ctx, "Unrelated", key="unrelated") }
		alicorn.region_end(ctx, id, reused, 0)
	}
}

// opened leaves the stale description check on, so each input also proves that
// the screen shows the result.
@(private="file")
opened :: proc(t: ^testing.T, app: ^App, check_stale := true) -> (h: Test_Handle(App), ok: bool) {
	if app.choice == 0 { app.choice = 1 }
	app.field, _ = ui.text_buffer("")
	status: Status
	h, status = open(app, render, width=400, height=400, check_stale=check_stale)
	if !testing.expect_value(t, status, Status.Ok) { return }
	// Everything is cached from here on.
	testing.expect_value(t, refresh(&h), Status.Ok)
	return h, true
}

@(private="file")
closed_with :: proc(h: ^Test_Handle(App), app: ^App) {
	close(h)
	ui.text_buffer_destroy(&app.field)
}

@(private="file")
act :: proc(t: ^testing.T, h: ^Test_Handle(App)) -> (semantic: alicorn.Semantic_ID, visual: alicorn.Node_ID) {
	found := find(h, Query{name="Act", match_name=true})
	defer destroy_find_result(&found)
	testing.expect(t, found.match == .Unique, "the control must be published once")
	return found.element.semantic_id, found.element.visual_node
}

@(private="file")
assist :: proc(h: ^Test_Handle(App), id: alicorn.Semantic_ID, action: alicorn.Semantic_Action, value: f64 = 0) -> Status {
	return step(h, Input{kind=.Semantic_Action, semantic_id=id, semantic_action=action,
		semantic_numeric=value, semantic_has_numeric=action == .Set_Value})
}

@(test)
test_region_delivers_activation :: proc(t: ^testing.T) {
	for kind in ([?]Kind{.Button, .Icon_Button}) {
		app := App{kind=kind}
		h, ok := opened(t, &app)
		defer closed_with(&h, &app)
		if !ok { return }
		testing.expect_value(t, click(&h, "Act"), Status.Ok)
		testing.expectf(t, app.count == 1, "%v: a click must run the handler once, ran %d", kind, app.count)
		semantic, visual := act(t, &h)
		testing.expect(t, alicorn.focus(h.runtime, visual), "the button takes focus")
		testing.expect_value(t, press_key(&h, .Space), Status.Ok)
		testing.expectf(t, app.count == 2, "%v: Space must run the handler once, ran %d", kind, app.count)
		testing.expect_value(t, press_key(&h, .Return), Status.Ok)
		testing.expectf(t, app.count == 3, "%v: Enter must run the handler once, ran %d", kind, app.count)
		testing.expect_value(t, assist(&h, semantic, .Press), Status.Ok)
		testing.expectf(t, app.count == 4, "%v: an assistive press must run the handler once, ran %d", kind, app.count)
		testing.expect_value(t, refresh(&h), Status.Ok)
		testing.expect_value(t, app.count, 4)
	}
}

@(test)
test_region_delivers_controlled_values :: proc(t: ^testing.T) {
	{
		app := App{kind=.Checkbox}
		h, ok := opened(t, &app)
		defer closed_with(&h, &app)
		if !ok { return }
		testing.expect_value(t, click(&h, "Act"), Status.Ok)
		testing.expect(t, app.checked, "a click checks the box")
		testing.expect_value(t, press_key(&h, .Space), Status.Ok)
		testing.expect(t, !app.checked, "Space clears it")
	}
	{
		app := App{kind=.Slider}
		h, ok := opened(t, &app)
		defer closed_with(&h, &app)
		if !ok { return }
		testing.expect_value(t, click(&h, "Act"), Status.Ok)
		testing.expectf(t, app.value == 50, "a click on the track must set the value, got %v", app.value)
		testing.expect_value(t, press_key(&h, .Right), Status.Ok)
		testing.expectf(t, app.value == 51, "an arrow key must step the value, got %v", app.value)
		semantic, _ := act(t, &h)
		testing.expect_value(t, assist(&h, semantic, .Increment), Status.Ok)
		testing.expectf(t, app.value == 52, "an assistive increment must step the value, got %v", app.value)
	}
	{
		app := App{kind=.Field}
		h, ok := opened(t, &app)
		defer closed_with(&h, &app)
		if !ok { return }
		testing.expect_value(t, click(&h, "Act"), Status.Ok)
		testing.expect_value(t, type_text(&h, "hello"), Status.Ok)
		testing.expectf(t, app.field.text == "hello", "typing must reach the buffer, got %q", app.field.text)
		testing.expect_value(t, press_key(&h, .Return), Status.Ok)
		testing.expect_value(t, app.submitted, 1)
	}
}

// The listbox shares the trigger's name, so the trigger is found by role too.
@(private="file")
SELECT :: Query{role=.Combo_Box, name="Act", match_role=true, match_name=true}

@(private="file")
click_select :: proc(h: ^Test_Handle(App)) -> Status {
	found := find(h, SELECT)
	defer destroy_find_result(&found)
	return click(h, &found.element)
}

@(test)
test_region_opens_and_closes_a_select :: proc(t: ^testing.T) {
	app := App{kind=.Select}
	h, ok := opened(t, &app)
	defer closed_with(&h, &app)
	if !ok { return }
	testing.expect_value(t, click_select(&h), Status.Ok)
	if !testing.expect(t, alicorn.context_menu_is_open(h.runtime), "a click opens the listbox") { return }
	testing.expect_value(t, refresh(&h), Status.Ok)
	testing.expect(t, alicorn.context_menu_is_open(h.runtime), "an unrelated update keeps it open")
	testing.expect_value(t, press_key(&h, .Down), Status.Ok)
	testing.expect_value(t, press_key(&h, .Return), Status.Ok)
	testing.expect_value(t, app.choice, 2)

	// Closing without a choice changes no revision, but the trigger is no longer
	// expanded. The stale check compares that too.
	testing.expect_value(t, click_select(&h), Status.Ok)
	testing.expect_value(t, press_key(&h, .Escape), Status.Ok)
	testing.expect(t, !alicorn.context_menu_is_open(h.runtime), "Escape closes the listbox")
	testing.expect_value(t, app.choice, 2)

	testing.expect_value(t, click_select(&h), Status.Ok)
	testing.expect_value(t, click(&h, "Three"), Status.Ok)
	testing.expect_value(t, app.choice, 3)

	found := find(&h, SELECT)
	defer destroy_find_result(&found)
	semantic := found.element.semantic_id
	testing.expect_value(t, assist(&h, semantic, .Expand), Status.Ok)
	testing.expect(t, alicorn.context_menu_is_open(h.runtime), "an assistive Expand opens the listbox")
	testing.expect_value(t, assist(&h, semantic, .Collapse), Status.Ok)
	testing.expect(t, !alicorn.context_menu_is_open(h.runtime), "an assistive Collapse closes it")
}

// A choice the application declines moves no revision either.
@(test)
test_region_select_closes_after_a_declined_choice :: proc(t: ^testing.T) {
	app := App{kind=.Select, forget_revision=true}
	h, ok := opened(t, &app, check_stale=false)
	defer closed_with(&h, &app)
	if !ok { return }
	testing.expect_value(t, click_select(&h), Status.Ok)
	testing.expect_value(t, click(&h, "Two"), Status.Ok)
	found := find(&h, SELECT)
	defer destroy_find_result(&found)
	testing.expect(t, .Expanded not_in found.element.states, "the trigger must not stay expanded")
}

@(test)
test_region_keeps_and_feeds_interaction_scopes :: proc(t: ^testing.T) {
	app := App{kind=.Scope}
	h, ok := opened(t, &app)
	defer closed_with(&h, &app)
	if !ok { return }
	semantic, visual := act(t, &h)
	testing.expect(t, alicorn.focus(h.runtime, visual), "the owner takes focus")
	for expected in 1..=2 {
		// The update between them reuses the region, which must not drop its scope.
		testing.expect_value(t, refresh(&h), Status.Ok)
		testing.expect_value(t, press_key(&h, .Right), Status.Ok)
		testing.expect_value(t, app.keys, expected)
	}
	testing.expect_value(t, assist(&h, semantic, .Increment), Status.Ok)
	testing.expect_value(t, app.adjusted, 1)
	testing.expect_value(t, click(&h, "Act"), Status.Ok)
	testing.expect_value(t, app.pointers, 1)
	testing.expect_value(t, len(h.runtime.interaction_scopes), 1)
}

@(test)
test_region_input_describes_every_enclosing_region :: proc(t: ^testing.T) {
	app := App{nested=true}
	h, ok := opened(t, &app)
	defer closed_with(&h, &app)
	if !ok { return }
	testing.expect_value(t, click(&h, "Act"), Status.Ok)
	testing.expect_value(t, app.count, 1)
	testing.expect(t, expect_text(&h, "count 1").ok, "the result is on screen")
}

@(test)
test_region_input_leaves_unrelated_regions_reused :: proc(t: ^testing.T) {
	app := App{}
	h, ok := opened(t, &app, check_stale=false)
	defer closed_with(&h, &app)
	if !ok { return }
	testing.expect_value(t, app.inner_runs, 1)
	testing.expect_value(t, app.other_runs, 1)
	for expected in 1..=3 {
		testing.expect_value(t, click(&h, "Act"), Status.Ok)
		testing.expect_value(t, app.count, expected)
		testing.expect_value(t, app.other_runs, 1)
		// Once to deliver the click, and once to show the result.
		testing.expect_value(t, app.inner_runs, 1+2*expected)
	}
	// The other way round: this handler changes nothing.
	inner := app.inner_runs
	testing.expect_value(t, click(&h, "Unrelated"), Status.Ok)
	testing.expect_value(t, app.inner_runs, inner)
	testing.expect_value(t, app.other_runs, 2)
	// Delivered input leaves nothing behind.
	testing.expect_value(t, refresh(&h), Status.Ok)
	testing.expect_value(t, app.inner_runs, inner)
	testing.expect_value(t, app.other_runs, 2)
	_ = advance_time(&h, 1_000_000_000)
	testing.expect_value(t, last_turn(&h).descriptions, 0)
}

@(test)
test_region_input_does_not_excuse_a_forgotten_revision :: proc(t: ^testing.T) {
	app := App{forget_revision=true}
	h, ok := opened(t, &app)
	defer closed_with(&h, &app)
	if !ok { return }
	testing.expect_value(t, click(&h, "Act"), Status.Stale_Description)
	testing.expect_value(t, app.count, 1)
}

@(test)
test_region_with_a_disabled_control_stays_reused :: proc(t: ^testing.T) {
	app := App{kind=.Disabled}
	h, ok := opened(t, &app, check_stale=false)
	defer closed_with(&h, &app)
	if !ok { return }
	_ = click(&h, "Act")
	testing.expect_value(t, app.count, 0)
	testing.expect_value(t, app.inner_runs, 1)
}

@(test)
test_region_input_with_explicit_updates :: proc(t: ^testing.T) {
	app := App{}
	app.field, _ = ui.text_buffer("")
	h, status := open_program(&app, ui.Program(App){render=render, explicit_interaction_updates=true},
		width=400, height=400, check_stale=false)
	defer closed_with(&h, &app)
	if !testing.expect_value(t, status, Status.Ok) { return }
	testing.expect_value(t, click(&h, "Act"), Status.Ok)
	testing.expect_value(t, app.count, 1)
}

@(private="file")
List_App :: struct { muted: [200]bool, revisions: [200]u64, runs: [200]int }

@(private="file")
list_render :: proc(app: ^List_App, ctx: ^ui.UI) {
	if list, open := ui.virtual_list(ctx, len(app.muted), 28, key="list", width=300, height=200, grow=0); open {
		for index in list.first..<list.last {
			if ui.key_scope(ctx, u64(index+1)) {
				id, reused := alicorn.region_begin(ctx, "row", app.revisions[index], style=ui.layout_style(.Row, height=28))
				if id != 0 && !reused {
					app.runs[index] += 1
					if ui.button(ctx, fmt.tprintf("%s %d", "Unmute" if app.muted[index] else "Mute", index), key="mute") {
						app.muted[index] = !app.muted[index]
						app.revisions[index] += 1
					}
				}
				alicorn.region_end(ctx, id, reused, 0)
			}
		}
	}
}

@(test)
test_region_rows_in_a_virtual_list_deliver_clicks :: proc(t: ^testing.T) {
	app: List_App
	h, status := open(&app, list_render, width=400, height=300, check_stale=false)
	defer close(&h)
	if !testing.expect_value(t, status, Status.Ok) { return }
	runs := app.runs
	testing.expect_value(t, click(&h, "Mute 2"), Status.Ok)
	testing.expect(t, app.muted[2], "the click mutes its row")
	testing.expect_value(t, click(&h, "Unmute 2"), Status.Ok)
	testing.expect(t, !app.muted[2], "a second click unmutes it")
	for count, index in app.runs {
		if index != 2 { testing.expectf(t, count == runs[index], "row %d must stay reused", index) }
	}
	testing.expect_value(t, step(&h, Input{kind=.Scroll, scroll={x=50, y=50, delta_y=-40}}), Status.Ok)
	testing.expect(t, app.runs[2] > 0, "the list still scrolls")
}
