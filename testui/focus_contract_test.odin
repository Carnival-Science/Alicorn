#+build !js
package testui

import "core:testing"
import alicorn "alicorn:runtime"
import ui "alicorn:ui"

// Focus after an assistive press, and after the focused control is disabled or
// removed. Every step also checks that input focus and the focus published to
// assistive technology name the same control.
@(private="file")
App :: struct {
	disabled: [4]bool,
	removed:  [4]bool,
	in_panel: bool,
	in_list:  bool,
	first:    bool,
	second:   bool,
}

@(private="file")
ROWS := [4]string{"One", "Two", "Three", "Four"}

@(private="file")
rows :: proc(app: ^App, ctx: ^ui.UI) {
	for label, index in ROWS {
		if app.removed[index] { continue }
		if ui.button(ctx, label, key=label, state={disabled=app.disabled[index]}) { app.first = true }
	}
}

@(private="file")
render :: proc(app: ^App, ctx: ^ui.UI) {
	if ui.column(ctx) {
		_ = ui.button(ctx, "Top")
		if app.in_list {
			shown: [dynamic; 4]string
			for label, index in ROWS { if !app.removed[index] { append(&shown, label) } }
			if list, ok := ui.virtual_list(ctx, len(shown), 28, key="list", height=200, grow=0); ok {
				for position in list.first..<list.last {
					if ui.button(ctx, shown[position], key=shown[position], height=28) { app.first = true }
				}
			}
		} else if app.in_panel {
			// A focusable ancestor must not win over a control beside the old one.
			region, _ := ui.scroll_region_begin(ctx, ui.layout_style(.Column), "rows", viewport_height=200, content_height=400, focusable=true)
			defer ui.scroll_region_end(ctx, region)
			rows(app, ctx)
		} else {
			if ui.column(ctx) { rows(app, ctx) }
		}
		_ = ui.button(ctx, "Bottom")
	}
}

@(private="file")
render_overlays :: proc(app: ^App, ctx: ^ui.UI) {
	if ui.dialog(ctx, "First", &app.first) {
		_ = ui.button(ctx, "Cancel")
		if ui.button(ctx, "More") { app.second = true }
	}
	if ui.dialog(ctx, "Second", &app.second) { _ = ui.button(ctx, "Done") }
}

@(private="file")
open_app :: proc(t: ^testing.T, app: ^App) -> (h: Test_Handle(App), ok: bool) {
	status: Status
	h, status = open_host(app, render, width=480, height=480, render_overlays=render_overlays, check_stale=true)
	return h, testing.expect_value(t, status, Status.Ok)
}

@(private="file")
query :: proc(name: string) -> Query { return {role=.Button, name=name, match_role=true, match_name=true} }

@(private="file")
focus_on :: proc(t: ^testing.T, h: ^Test_Handle(App), name: string, loc := #caller_location) {
	found := find(h, query(name))
	defer destroy_find_result(&found)
	testing.expect_value(t, found.match, Find_Match.Unique, loc=loc)
	testing.expect(t, alicorn.focus(h.runtime, found.element.visual_node), loc=loc)
	refresh(h)
}

@(private="file")
assistive_press :: proc(t: ^testing.T, h: ^Test_Handle(App), name: string, loc := #caller_location) {
	found := find(h, query(name))
	defer destroy_find_result(&found)
	testing.expect_value(t, found.match, Find_Match.Unique, loc=loc)
	testing.expect(t, alicorn.semantic_action_request(h.runtime, found.element.semantic_id, .Press), loc=loc)
	refresh(h)
}

@(private="file")
expect_focus :: proc(t: ^testing.T, h: ^Test_Handle(App), name: string, loc := #caller_location) {
	refresh(h)
	found := find(h, query(name))
	defer destroy_find_result(&found)
	if !testing.expect_value(t, found.match, Find_Match.Unique, loc=loc) { return }
	actual := "nothing"
	if node, ok := h.runtime.nodes[alicorn.focused_node(h.runtime)]; ok { actual = h.runtime.semantic_entities[node.semantic_id].node.label }
	testing.expectf(t, alicorn.focused_node(h.runtime) == found.element.visual_node, "expected focus on %q, got %q", name, actual, loc=loc)
	testing.expect(t, h.runtime.semantic_keyboard_focus == found.element.semantic_id, "published focus should name the same control", loc=loc)
}

@(test)
test_focus_returns_to_a_control_opened_by_an_assistive_press :: proc(t: ^testing.T) {
	app: App
	h, ok := open_app(t, &app)
	defer close(&h)
	if !ok { return }
	focus_on(t, &h, "Top")
	assistive_press(t, &h, "Two")
	testing.expect(t, app.first)
	assistive_press(t, &h, "More")
	testing.expect(t, app.second)
	expect_focus(t, &h, "Done")
	app.second = false
	alicorn.invalidate_root(h.runtime, "test closes the second dialog")
	expect_focus(t, &h, "More")
	app.first = false
	alicorn.invalidate_root(h.runtime, "test closes the first dialog")
	expect_focus(t, &h, "Two")
}

@(test)
test_focus_moves_to_the_neighbour_of_a_disabled_control :: proc(t: ^testing.T) {
	for in_panel in ([]bool{false, true}) {
		app := App{in_panel=in_panel}
		h, ok := open_app(t, &app)
		defer close(&h)
		if !ok { return }
		focus_on(t, &h, "Three")
		steps := [?]struct{index: int, expected: string}{{2, "Four"}, {3, "Two"}, {1, "One"}}
		for step in steps {
			app.disabled[step.index] = true
			alicorn.invalidate_root(h.runtime, "test disables a row")
			expect_focus(t, &h, step.expected)
		}
	}
}

@(test)
test_focus_leaves_a_group_with_nothing_left_to_focus :: proc(t: ^testing.T) {
	app: App
	h, ok := open_app(t, &app)
	defer close(&h)
	if !ok { return }
	focus_on(t, &h, "Two")
	app.disabled = true
	alicorn.invalidate_root(h.runtime, "test disables every row")
	expect_focus(t, &h, "Bottom")
}

@(test)
test_focus_moves_to_the_neighbour_of_a_removed_control :: proc(t: ^testing.T) {
	app: App
	h, ok := open_app(t, &app)
	defer close(&h)
	if !ok { return }
	focus_on(t, &h, "Three")
	steps := [?]struct{index: int, expected: string}{{2, "Four"}, {3, "Two"}, {1, "One"}}
	for step in steps {
		app.removed[step.index] = true
		alicorn.invalidate_root(h.runtime, "test removes a row")
		expect_focus(t, &h, step.expected)
	}
}

// Confirming a deletion removes the row that opened the dialog, sometimes while
// the dialog is still open.
@(test)
test_focus_returns_beside_an_opener_that_was_removed :: proc(t: ^testing.T) {
	for variant in 0..<4 {
		removed_first := variant%2 == 1
		app := App{in_list=variant >= 2}
		h, ok := open_app(t, &app)
		defer close(&h)
		if !ok { return }
		focus_on(t, &h, "Top")
		assistive_press(t, &h, "Two")
		app.removed[1] = true
		if removed_first {
			alicorn.invalidate_root(h.runtime, "test removes the opener")
			expect_focus(t, &h, "Cancel")
		}
		app.first = false
		alicorn.invalidate_root(h.runtime, "test closes the dialog")
		expect_focus(t, &h, "Three")
	}
}

// Focus can land on a neighbour that does something quite different, while the
// key that pressed the old control is still down.
@(test)
test_a_held_key_does_not_press_the_control_that_receives_focus :: proc(t: ^testing.T) {
	for key in ([]Key{.Return, .Space}) {
		app: App
		h, ok := open_app(t, &app)
		defer close(&h)
		if !ok { return }
		focus_on(t, &h, "Two")
		app.disabled[1] = true
		alicorn.invalidate_root(h.runtime, "test disables a row")
		expect_focus(t, &h, "Three")
		for _ in 0..<3 { testing.expect_value(t, step(&h, {kind=.Key, key=key, repeat=true}), Status.Ok) }
		testing.expectf(t, !app.first, "a held %v pressed the neighbour", key)
		testing.expect_value(t, step(&h, {kind=.Key, key=key}), Status.Ok)
		testing.expectf(t, app.first, "a new %v should press the focused control", key)
	}
}
