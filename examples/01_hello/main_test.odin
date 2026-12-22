package main

import "core:fmt"
import "core:testing"
import testui "alicorn:testui"
import ui "alicorn:ui"

@(test)
test_hello_counts_once_per_click :: proc(t: ^testing.T) {
	app := App{}
	h, status := testui.open(&app, render, width=720, height=480)
	if !testing.expect_value(t, status, testui.Status.Ok) { return }
	defer testui.close(&h)

	// Query the current label after each click. The button keeps its identity.
	initial_id: ui.Node_ID
	for count in 0..=3 {
		if !testing.expect_value(t, app.count, count) { return }
		testing.expect(t, testui.expect_text(&h, "Hello, Alicorn").ok)
		name := fmt.tprintf("Count: %d", count)
		button := testui.find(&h, {role=.Button, name=name, match_role=true, match_name=true})
		defer testui.destroy_find_result(&button)
		if !testing.expectf(t, button.match == .Unique, "expected one button named %q", name) { return }
		if count == 0 {
			initial_id = button.element.visual_node
		} else {
			testing.expect_value(t, button.element.visual_node, initial_id)
		}
		if count == 3 { break }
		if !testing.expect_value(t, testui.click(&h, &button.element), testui.Status.Ok) { return }
	}
}
