#+build !js
package alicorn

import "core:testing"

@(private="file")
FOCUS_VISUAL_FONT :: #load("../assets/fonts/AtkinsonHyperlegibleNext-Variable.ttf")

@(private="file")
focus_visual_build :: proc(rt: ^Runtime) -> (plain, content: Node_ID) {
	ui, should_build := begin_frame(rt)
	if !should_build { return }
	container_begin(&ui, .Root, key=key_string("root"), style=layout_style(.Column, gap=8))
	plain = text_field(&ui, "plain", key=key_string("plain-field"), style=layout_style(width=200, height=28))
	content = text_field(&ui, "search", key=key_string("content-field"), style=layout_style(width=200, height=28))
	_ = text_field_focus_visual(&ui, content, .Content)
	container_end(&ui)
	end_frame(&ui)
	return
}

@(private="file")
focus_visual_focus :: proc(rt: ^Runtime, id: Node_ID) {
	node := rt.nodes[id]
	x, y := node.bounds.x+node.bounds.w/2, node.bounds.y+node.bounds.h/2
	_ = process_pointer(rt, Pointer_Event{kind=.Down, button=POINTER_BUTTON_PRIMARY, x=x, y=y, timestamp_ns=1})
	_ = process_pointer(rt, Pointer_Event{kind=.Up, button=POINTER_BUTTON_PRIMARY, x=x, y=y, timestamp_ns=1})
	ui, ready := begin_presentation_frame(rt)
	if ready { end_presentation_frame(&ui) } else {
		_, _ = focus_visual_build(rt)
		ui, ready = begin_presentation_frame(rt)
		if ready { end_presentation_frame(&ui) }
	}
}

// focus_outline_commands counts the field's one-pixel outline sides painted in
// the focus colour.
@(private="file")
focus_outline_commands :: proc(rt: ^Runtime, id: Node_ID) -> (count: int) {
	focus := style_environment_color(rt, rt.nodes[id].style_environment, .Focus)
	for command in rt.display {
		if command.owner != id { continue }
		if color, ok := paint_surface_color(command); ok && color == focus { count += 1 }
	}
	return
}

@(test)
test_content_focus_visual_draws_no_ring_and_hides_the_host_marker :: proc(t: ^testing.T) {
	rt := new_runtime(Rect{0, 0, 300, 120})
	defer destroy_runtime(&rt)
	testing.expect(t, text_engine_load_font(&rt.text_engine, FOCUS_VISUAL_FONT), "the test needs the UI font")
	plain, content := focus_visual_build(&rt)
	if plain == 0 || content == 0 { testing.expect(t, false, "fields should be retained"); return }

	focus_visual_focus(&rt, plain)
	testing.expect(t, rt.focused == plain, "the plain field takes focus")
	testing.expect(t, focus_outline_commands(&rt, plain) > 0, "an ordinary field draws its focus ring")
	snapshot := semantic_snapshot(&rt)
	testing.expect(t, !snapshot.keyboard_focus_indicator_hidden, "an ordinary field keeps the host's focus marker")
	semantic_snapshot_destroy(&snapshot)

	focus_visual_focus(&rt, content)
	testing.expect(t, rt.focused == content, "the content-focus field takes focus")
	testing.expect(t, focus_outline_commands(&rt, content) == 0, "a content-focus field draws no ring on the canvas")
	snapshot = semantic_snapshot(&rt)
	testing.expect(t, snapshot.keyboard_focus_indicator_hidden, "a content-focus field asks the host to omit its focus marker")
	semantic_snapshot_destroy(&snapshot)
}
