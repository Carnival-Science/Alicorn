#+build !js
package alicorn

import "core:testing"

// Caret blink: the focused field's caret alternates on one deadline, and a
// blink-only frame repaints that field without describing, laying out or
// shaping anything.

@(private="file")
BLINK_FONT :: #load("../assets/fonts/AtkinsonHyperlegibleNext-Variable.ttf")

@(private="file")
blink_build :: proc(rt: ^Runtime) -> (field, other: Node_ID) {
	ui, should_build := begin_frame(rt)
	if !should_build { return }
	container_begin(&ui, .Root, key=key_string("root"), style=layout_style(.Column, gap=8))
	field = text_field(&ui, "hello", key=key_string("blink-field"), style=layout_style(width=200, height=28))
	other = text_field(&ui, "other", key=key_string("blink-other"), style=layout_style(width=200, height=28))
	container_end(&ui)
	end_frame(&ui)
	return
}

// blink_present repaints whatever is pending and reports whether a presentation
// frame was needed at all.
@(private="file")
blink_present :: proc(rt: ^Runtime) -> bool {
	ui, ready := begin_presentation_frame(rt)
	if ready { end_presentation_frame(&ui) }
	return ready
}

// blink_carets counts the thin accent-coloured rectangles the field painted: its
// caret (the field's own border and focus outline are other colours).
@(private="file")
blink_carets :: proc(rt: ^Runtime, id: Node_ID) -> (count: int) {
	accent := style_environment_color(rt, rt.nodes[id].style_environment, .Accent)
	for command in rt.display {
		if command.owner != id { continue }
		if color, ok := paint_surface_color(command); ok && color == accent && command.bounds.w <= 3 { count += 1 }
	}
	return
}

@(private="file")
blink_click :: proc(rt: ^Runtime, id: Node_ID, timestamp_ns: u64) {
	node := rt.nodes[id]
	x, y := node.bounds.x+node.bounds.w-6, node.bounds.y+node.bounds.h/2
	_ = process_pointer(rt, Pointer_Event{kind=.Down, button=POINTER_BUTTON_PRIMARY, x=x, y=y, timestamp_ns=timestamp_ns})
	_ = process_pointer(rt, Pointer_Event{kind=.Up, button=POINTER_BUTTON_PRIMARY, x=x, y=y, timestamp_ns=timestamp_ns})
	blink_settle(rt)
}

// blink_settle completes the application's own response to input: the
// description it requested, then the paint that follows it.
@(private="file")
blink_settle :: proc(rt: ^Runtime) {
	if !blink_present(rt) {
		_, _ = blink_build(rt)
		_ = blink_present(rt)
	}
}

@(private="file")
blink_work :: struct { descriptions, layouts, measures, shapes: u64 }

@(private="file")
blink_work_now :: proc(rt: ^Runtime) -> blink_work {
	s := rt.stats
	return {s.descriptions_emitted, s.layout_updates, s.measure_requests, s.text_shape_requests}
}

@(test)
test_caret_blinks_on_one_deadline_without_description_layout_or_shaping :: proc(t: ^testing.T) {
	rt := new_runtime(Rect{0, 0, 300, 120})
	defer destroy_runtime(&rt)
	testing.expect(t, text_engine_load_font(&rt.text_engine, BLINK_FONT), "the test needs the UI font")
	field, other := blink_build(&rt)
	if field == 0 || other == 0 { testing.expect(t, false, "fields should be retained"); return }
	_ = blink_present(&rt)
	HALF :: CARET_BLINK_DEFAULT_HALF_PERIOD_NS
	T :: u64(1_000_000_000)

	testing.expect(t, caret_blink_next_deadline(&rt, T) == 0, "an unfocused field arms no deadline")
	blink_click(&rt, field, T)
	testing.expect(t, rt.focused == field && blink_carets(&rt, field) == 1, "a focused field paints its caret")
	deadline := caret_blink_next_deadline(&rt, T)
	testing.expect(t, deadline == T+HALF, "the first deadline is one half period after the host's clock")
	testing.expect(t, caret_blink_next_deadline(&rt, T+10) == deadline, "asking again does not move the deadline")

	before := blink_work_now(&rt)
	testing.expect(t, !caret_blink_advance(&rt, deadline-1), "nothing flips before the deadline")
	testing.expect(t, caret_blink_advance(&rt, deadline), "the phase flips at the deadline")
	testing.expect(t, blink_present(&rt) && blink_carets(&rt, field) == 0, "the off phase repaints the field without its caret")
	testing.expect(t, caret_blink_next_deadline(&rt, deadline) == deadline+HALF, "one deadline per phase, no polling")
	testing.expect(t, caret_blink_advance(&rt, deadline+HALF), "the next phase flips")
	testing.expect(t, blink_present(&rt) && blink_carets(&rt, field) == 1, "the on phase paints the caret again")
	after := blink_work_now(&rt)
	testing.expect(t, before == after, "blink-only frames emit no descriptions and do no layout, measurement or text shaping")
	testing.expect(t, !rt.invalidated, "a blink never invalidates the application description")
}

@(test)
test_caret_blink_restarts_visible_after_input_and_stops_when_solid :: proc(t: ^testing.T) {
	rt := new_runtime(Rect{0, 0, 300, 120})
	defer destroy_runtime(&rt)
	testing.expect(t, text_engine_load_font(&rt.text_engine, BLINK_FONT), "the test needs the UI font")
	field, other := blink_build(&rt)
	if field == 0 { return }
	_ = blink_present(&rt)
	HALF :: CARET_BLINK_DEFAULT_HALF_PERIOD_NS
	T :: u64(5_000_000_000)
	blink_click(&rt, field, T)
	deadline := caret_blink_next_deadline(&rt, T)
	_ = caret_blink_advance(&rt, deadline)
	_ = blink_present(&rt)
	testing.expect(t, blink_carets(&rt, field) == 0, "the caret is in its off phase")

	// A no-op edit does not move the caret, but it is still input: the caret returns.
	change := process_text_edit(&rt, field, Text_Edit{kind=.Delete})
	text_change_destroy(&rt, &change)
	_ = blink_present(&rt)
	testing.expect(t, blink_carets(&rt, field) == 1, "input shows the caret at once")
	testing.expect(t, caret_blink_next_deadline(&rt, deadline+7) == deadline+7+HALF, "input restarts the cycle from the host's clock")

	// A selection keeps the caret solid and arms nothing.
	testing.expect(t, set_text_selection(&rt, field, 0, 3), "select some text")
	testing.expect(t, caret_blink_next_deadline(&rt, deadline) == 0, "a selection arms no blink deadline")

	// Collapsing it blinks again; an inactive window and a platform preference stop it.
	testing.expect(t, set_text_position(&rt, field, Text_Position{5, .Leading}), "collapse the selection")
	testing.expect(t, caret_blink_next_deadline(&rt, deadline) != 0, "a collapsed caret blinks")
	text_caret_blink_set_window_active(&rt, false)
	testing.expect(t, caret_blink_next_deadline(&rt, deadline) == 0, "an inactive window arms nothing")
	text_caret_blink_set_window_active(&rt, true)
	text_caret_blink_configure(&rt, 0, false)
	testing.expect(t, caret_blink_next_deadline(&rt, deadline) == 0, "a platform preference for a solid caret arms nothing")
	text_caret_blink_configure(&rt, 250_000_000, true)
	testing.expect(t, caret_blink_next_deadline(&rt, deadline) == deadline+250_000_000, "the platform's half period is used")
}

@(test)
test_caret_blink_leaves_no_deadline_when_focus_moves_away :: proc(t: ^testing.T) {
	rt := new_runtime(Rect{0, 0, 300, 120})
	defer destroy_runtime(&rt)
	testing.expect(t, text_engine_load_font(&rt.text_engine, BLINK_FONT), "the test needs the UI font")
	field, other := blink_build(&rt)
	if field == 0 || other == 0 { return }
	_ = blink_present(&rt)
	T :: u64(9_000_000_000)
	blink_click(&rt, field, T)
	deadline := caret_blink_next_deadline(&rt, T)
	_ = caret_blink_advance(&rt, deadline)
	_ = blink_present(&rt)
	blink_click(&rt, other, deadline+1)
	testing.expect(t, rt.focused == other, "focus moved")
	testing.expect(t, blink_carets(&rt, other) == 1, "a newly focused field starts with its caret visible")
	next := caret_blink_next_deadline(&rt, deadline+1)
	testing.expect(t, next == deadline+1+CARET_BLINK_DEFAULT_HALF_PERIOD_NS, "the cycle restarts for the new field")
	rt.focused = 0
	testing.expect(t, caret_blink_next_deadline(&rt, next) == 0, "no focused field, no wake")
	testing.expect(t, !caret_blink_advance(&rt, next+1), "nothing to flip")
}

// A caret whose ends differ only in affinity is still a caret, not a selection.
@(test)
test_caret_blink_treats_equal_bytes_with_different_affinity_as_a_caret :: proc(t: ^testing.T) {
	rt := new_runtime(Rect{0, 0, 300, 120})
	defer destroy_runtime(&rt)
	testing.expect(t, text_engine_load_font(&rt.text_engine, BLINK_FONT), "the test needs the UI font")
	field, other := blink_build(&rt)
	if field == 0 || other == 0 { return }
	_ = blink_present(&rt)
	blink_click(&rt, field, 1_000_000_000)
	node := rt.nodes[field]
	node.selection_anchor = Text_Position{3, .Leading}
	node.selection_focus = Text_Position{3, .Trailing}
	testing.expect(t, caret_blink_next_deadline(&rt, 1_000_000_000) != 0, "equal bytes are a collapsed caret whatever the affinity")
}
