package main

import "core:fmt"
import "core:testing"
import testui "alicorn:testui"

@(test)
test_hello_uses_standard_accessible_ui_controls :: proc(t: ^testing.T) {
	app := App{}
	h, status := testui.open(&app, render, width=720, height=480)
	if !testing.expect_value(t, status, testui.Status.Ok) { return }
	defer testui.close(&h)
	if !testing.expect(t, testui.expect_text(&h, "Hello, Alicorn").ok,
		"the starter greeting is visible") { return }

	initial := testui.find(&h, testui.Query{role=.Button, name="Count: 0", match_role=true, match_name=true})
	defer testui.destroy_find_result(&initial)
	if !testing.expect_value(t, initial.match, testui.Find_Match.Unique) { return }
	initial_id := initial.element.visual_node
	testing.expect_value(t, app.count, 0)
	if !testing.expect_value(t, testui.click(&h, &initial.element), testui.Status.Ok) { return }
	testing.expect_value(t, app.count, 1)

	updated := testui.find(&h, testui.Query{role=.Button, name="Count: 1", match_role=true, match_name=true})
	defer testui.destroy_find_result(&updated)
	testing.expect_value(t, updated.match, testui.Find_Match.Unique)
	testing.expect(t, updated.element.visual_node == initial_id,
		"the keyless single button keeps its identity at the same call site as its label changes")
}

// The same render procedure ui.run receives, driven through the public testui
// package with no Runtime fields: one click changes the state once and the
// keyless button, whose label carries the count, follows it.
@(test)
test_hello_counts_once_per_click_through_testui :: proc(t: ^testing.T) {
	app := App{}
	h, status := testui.open(&app, render, width=720, height=480)
	defer testui.close(&h)
	if !testing.expect_value(t, status, testui.Status.Ok) { return }

	for expected in 1..=3 {
		label := testui.find(&h, testui.Query{role=.Button, name=fmt_count(expected-1), match_role=true, match_name=true})
		defer testui.destroy_find_result(&label)
		if !testing.expectf(t, label.match == .Unique, "button %q should be published once", fmt_count(expected-1)) { return }
		testing.expect_value(t, testui.click(&h, &label.element), testui.Status.Ok)
		testing.expect_value(t, app.count, expected)
		if expected == 1 {
			updated_label := testui.find(&h, testui.Query{role=.Button, name="Count: 1", match_role=true, match_name=true})
			defer testui.destroy_find_result(&updated_label)
			testing.expect_value(t, updated_label.match, testui.Find_Match.Unique)
		}
	}
	shown := testui.find(&h, testui.Query{role=.Button, name="Count: 3", match_role=true, match_name=true})
	defer testui.destroy_find_result(&shown)
	testing.expect_value(t, shown.match, testui.Find_Match.Unique)
	testing.expect_value(t, testui.expect_text(&h, "Hello, Alicorn").ok, true)
}

@(private="file")
fmt_count :: proc(count: int) -> string {
	return fmt.tprintf("Count: %d", count)
}
