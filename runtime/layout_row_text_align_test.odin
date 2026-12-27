#+build !js

package alicorn

import "core:fmt"
import "core:testing"

// A Row aligns a text's own line box, not a box as tall as the Row. Text with no
// height used to receive the whole Row height, which left .Center and .End no
// free space to divide and drew every label at the top.

ROW_TEXT_ALIGN_FONT :: #load("../assets/fonts/AtkinsonHyperlegibleNext-Variable.ttf")

@(private="file")
Row_Text :: struct {
	value: string,
	style: Layout_Style,
	text_style: Text_Style,
}

@(private="file")
row_text :: proc(value: string, style := DEFAULT_STYLE, size: f32 = 0) -> Row_Text {
	text_style := DEFAULT_TEXT_STYLE
	if size > 0 { text_style.font_size = size }
	return {value, style, text_style}
}

@(private="file")
row_text_runtime :: proc() -> Runtime {
	rt := new_runtime(Rect{0, 0, 600, 400})
	_ = text_engine_load_font(&rt.text_engine, ROW_TEXT_ALIGN_FONT)
	return rt
}

// The Row sits below a spacer, so an offset that forgets the Row's origin fails.
@(private="file")
row_text_describe :: proc(rt: ^Runtime, texts: []Row_Text, height: f32, align: Align, ids: []Node_ID, padding: f32 = 0) -> (row: Node_ID) {
	invalidate_root(rt, "row text alignment fixture")
	ui, build := begin_frame(rt)
	if !build { return }
	container_begin(&ui, .Root, key=key_string("row-align-root"), style=layout_style(.Column, width=600, height=400))
	container_begin(&ui, .Container, key=key_string("row-align-spacer"), style=layout_style(.Column, height=10))
	container_end(&ui)
	row = container_begin(&ui, .Container, key=key_string("row-align-row"),
		style=layout_style(.Row, width=500, height=height, gap=8, align=align, padding=padding))
	for item, index in texts {
		ids[index] = text(&ui, item.value, key=u64(index+1), style=item.style, text_style=item.text_style)
		_ = semantic_static_text(&ui)
	}
	container_end(&ui)
	container_end(&ui)
	end_frame(&ui)
	return
}

@(private="file")
row_text_near :: proc(a, b: f32) -> bool { return abs(a-b) < 0.01 }

// expect_row_text checks each text box against the line height its font gives.
@(private="file")
expect_row_text :: proc(t: ^testing.T, rt: ^Runtime, row: Node_ID, ids: []Node_ID, align: Align, label: string) {
	bounds := rt.nodes[row].bounds
	for id, index in ids {
		node := rt.nodes[id]
		line_box := node.text_run.height
		free := bounds.h-line_box
		top := bounds.y
		#partial switch align {
		case .Center: top += free/2
		case .End: top += free
		}
		testing.expectf(t, row_text_near(node.bounds.h, line_box) && row_text_near(node.bounds.y, top),
			"%s %v text %d: box %v, wanted y %.3f and height %.3f", label, align, index, node.bounds, top, line_box)
	}
}

ROW_TEXT_FREE_ALIGNMENTS :: [3]Align{.Start, .Center, .End}

@(test)
test_row_aligns_the_line_box_of_text :: proc(t: ^testing.T) {
	wrapped := layout_style(width=70)
	Case :: struct { label: string, texts: []Row_Text, height: f32 }
	cases := [?]Case{
		{"single line", {row_text("ABC"), row_text("gyp"), row_text("123")}, 60},
		{"several lines", {row_text("one\ntwo\nthree"), row_text("one")}, 90},
		{"wrapped", {row_text("a sentence that wraps", wrapped), row_text("beside it")}, 120},
		{"grown", {row_text("grown", layout_style(grow=1)), row_text("beside it")}, 60},
		{"mixed sizes", {row_text("small", size=11), row_text("large", size=28)}, 70},
		{"taller than the row", {row_text("one\ntwo\nthree"), row_text("large", size=28)}, 20},
	}
	for item in cases {
		for align in ROW_TEXT_FREE_ALIGNMENTS {
			rt := row_text_runtime()
			defer destroy_runtime(&rt)
			ids: [3]Node_ID
			row := row_text_describe(&rt, item.texts, item.height, align, ids[:])
			expect_row_text(t, &rt, row, ids[:len(item.texts)], align, item.label)
		}
	}
	// The case above proves nothing unless its text really wrapped.
	rt := row_text_runtime()
	defer destroy_runtime(&rt)
	ids: [1]Node_ID
	_ = row_text_describe(&rt, {row_text("a sentence that wraps", wrapped)}, 120, .Center, ids[:])
	testing.expect(t, text_node_line_count(&rt, ids[0]) > 1, "the narrow text should wrap")
}

@(test)
test_row_text_alignment_ignores_glyph_ink :: proc(t: ^testing.T) {
	rt := row_text_runtime()
	defer destroy_runtime(&rt)
	ids: [4]Node_ID
	_ = row_text_describe(&rt, {row_text("ABC"), row_text("gyp"), row_text("123"), row_text("---")}, 40, .Center, ids[:])
	first := rt.nodes[ids[0]]
	for id in ids {
		node := rt.nodes[id]
		testing.expectf(t, node.bounds.y == first.bounds.y && node.bounds.h == first.bounds.h &&
			node.text_run.lines[0].baseline == first.text_run.lines[0].baseline,
			"%q should share the line box of %q: %v and %v", node.text, first.text, node.bounds, first.bounds)
	}
}

@(test)
test_row_keeps_authored_text_heights :: proc(t: ^testing.T) {
	for align in ROW_TEXT_FREE_ALIGNMENTS {
		rt := row_text_runtime()
		defer destroy_runtime(&rt)
		ids: [3]Node_ID
		row := row_text_describe(&rt, {
			row_text("fixed", layout_style(height=32)),
			row_text("at least", layout_style(min_height=36)),
			row_text("at\nmost", layout_style(max_height=12)),
		}, 60, align, ids[:])
		bounds := rt.nodes[row].bounds
		for height, index in ([3]f32{32, 36, 12}) {
			top := bounds.y
			#partial switch align {
			case .Center: top += (60-height)/2
			case .End: top += 60-height
			}
			got := rt.nodes[ids[index]].bounds
			testing.expectf(t, row_text_near(got.h, height) && row_text_near(got.y, top),
				"%v text %d: box %v, wanted y %.3f and height %.3f", align, index, got, top, height)
		}
	}
}

@(test)
test_row_stretch_still_fills_text :: proc(t: ^testing.T) {
	rt := row_text_runtime()
	defer destroy_runtime(&rt)
	ids: [2]Node_ID
	row := row_text_describe(&rt, {row_text("one"), row_text("large", size=28)}, 60, .Stretch, ids[:], padding=4)
	bounds := rt.nodes[row].bounds
	for id in ids {
		got := rt.nodes[id].bounds
		testing.expectf(t, got.y == bounds.y+4 && got.h == bounds.h-8, "stretched text should fill the row's content height, got %v", got)
	}
}

@(test)
test_row_baseline_text_shares_a_baseline_in_its_own_box :: proc(t: ^testing.T) {
	rt := row_text_runtime()
	defer destroy_runtime(&rt)
	ids: [3]Node_ID
	row := row_text_describe(&rt, {row_text("small", size=11), row_text("large", size=28), row_text("two\nlines")}, 60, .Baseline, ids[:])
	baseline :: proc(node: ^Node) -> f32 { return node.bounds.y+node.text_run.lines[0].baseline }
	large := rt.nodes[ids[1]]
	testing.expect(t, row_text_near(large.bounds.y, rt.nodes[row].bounds.y), "the deepest baseline sits at the top of the row")
	for id in ids {
		node := rt.nodes[id]
		testing.expectf(t, row_text_near(baseline(node), baseline(large)), "%q baseline %.3f, wanted %.3f", node.text, baseline(node), baseline(large))
		testing.expectf(t, row_text_near(node.bounds.h, node.text_run.height), "%q box %v should hold its lines only", node.text, node.bounds)
	}
}

@(test)
test_row_centers_text_beside_controls_and_icons :: proc(t: ^testing.T) {
	rt := row_text_runtime()
	defer destroy_runtime(&rt)
	invalidate_root(&rt, "row text beside controls")
	ui, build := begin_frame(&rt)
	if !build { return }
	container_begin(&ui, .Root, key=key_string("controls-root"), style=layout_style(.Column, width=600, height=400))
	// One Row has its own height; the other takes it from the button.
	rows, labels, buttons, icons: [2]Node_ID
	for height, index in ([2]f32{44, LAYOUT_SIZE_FIT_CONTENT}) {
		rows[index] = container_begin(&ui, .Container, key=u64(index+1), style=layout_style(.Row, width=500, height=height, gap=8, align=.Center))
		labels[index] = text(&ui, "Volume", key=key_string("label"))
		_ = button(&ui, "Mute", key="mute", style=layout_style(height=32))
		buttons[index] = current_node_last_child(&ui)
		icons[index] = icon(&ui, .Search, key="icon", size=16)
		container_end(&ui)
	}
	container_end(&ui)
	end_frame(&ui)
	middle :: proc(node: ^Node) -> f32 { return node.bounds.y+node.bounds.h/2 }
	for row, index in rows {
		label, control, symbol := rt.nodes[labels[index]], rt.nodes[buttons[index]], rt.nodes[icons[index]]
		wanted := middle(rt.nodes[row])
		testing.expectf(t, row_text_near(middle(label), wanted) && row_text_near(middle(control), wanted) && row_text_near(middle(symbol), wanted),
			"row %d centre %.3f: label %v, button %v, icon %v", index, wanted, label.bounds, control.bounds, symbol.bounds)
		// The label and the button's own label are one line of the same font.
		if label.text_run.size == control.text_run.size {
			button_line := control.bounds.y+(control.bounds.h-control.text_run.height)/2
			testing.expectf(t, row_text_near(label.bounds.y, button_line), "row %d label at %.3f, button text at %.3f", index, label.bounds.y, button_line)
		}
	}
}

// A changed text replays its retained measurement. A height that comes from the
// text must move with it, as a fresh layout would place it.
@(test)
test_row_text_change_matches_a_fresh_layout :: proc(t: ^testing.T) {
	values := [?]string{"one", "one\ntwo", "a sentence long enough to wrap in its width", "one\ntwo\nthree\nfour", "", "one"}
	for align in Align {
		for height in ([2]f32{50, LAYOUT_SIZE_FIT_CONTENT}) {
			rt := row_text_runtime()
			defer destroy_runtime(&rt)
			for value in values {
				texts := []Row_Text{
					row_text(value, layout_style(width=90)), row_text(value), row_text(value, layout_style(grow=1)), row_text("still", size=20),
				}
				ids, fresh_ids: [4]Node_ID
				_ = row_text_describe(&rt, texts, height, align, ids[:])
				fresh := row_text_runtime()
				_ = row_text_describe(&fresh, texts, height, align, fresh_ids[:])
				for id, index in ids {
					testing.expectf(t, rt.nodes[id].bounds == fresh.nodes[fresh_ids[index]].bounds,
						"%v height %.0f, %q, text %d: retained %v, fresh %v", align, height, value, index,
						rt.nodes[id].bounds, fresh.nodes[fresh_ids[index]].bounds)
				}
				testing.expect(t, layout_composition_test_geometry_matches(&rt, &fresh), fmt.tprintf("%v %q must match a fresh runtime", align, value))
				destroy_runtime(&fresh)
			}
		}
	}
}

@(test)
test_row_realignment_matches_a_fresh_layout :: proc(t: ^testing.T) {
	rt := row_text_runtime()
	defer destroy_runtime(&rt)
	texts := []Row_Text{row_text("one"), row_text("large", size=28)}
	for align in ([?]Align{.Stretch, .Center, .Stretch, .End, .Baseline, .Start, .Stretch}) {
		ids, fresh_ids: [2]Node_ID
		_ = row_text_describe(&rt, texts, 60, align, ids[:])
		fresh := row_text_runtime()
		defer destroy_runtime(&fresh)
		_ = row_text_describe(&fresh, texts, 60, align, fresh_ids[:])
		testing.expectf(t, layout_composition_test_geometry_matches(&rt, &fresh), "%v must match a fresh runtime", align)
	}
}

// Everything that reads the text's box agrees on the smaller one, and a pointer
// at the row's edge still reaches the nearest character.
@(test)
test_centered_row_text_bounds_agree :: proc(t: ^testing.T) {
	rt := row_text_runtime()
	defer destroy_runtime(&rt)
	ids: [1]Node_ID
	row := row_text_describe(&rt, {row_text("Volume")}, 60, .Center, ids[:])
	node, row_bounds := rt.nodes[ids[0]], rt.nodes[row].bounds
	box := layout_node_finalized_geometry(&rt, ids[0]).bounds
	testing.expect(t, box.y > row_bounds.y && box.y+box.h < row_bounds.y+row_bounds.h, "the box sits inside the row")
	described: int
	for _, entity in rt.semantic_entities {
		if entity.node.visual_node != ids[0] { continue }
		described += 1
		testing.expectf(t, entity.node.bounds == box, "assistive technology sees %v, drawn %v", entity.node.bounds, box)
	}
	testing.expect(t, described > 0, "the text is described to assistive technology")
	testing.expect(t, node.clip.h > node.bounds.h, "the row does not start clipping its text")
	line, line_ok := text_node_line_geometry(&rt, ids[0], 0)
	testing.expect(t, line_ok && line.bounds.y >= box.y && line.bounds.y+line.bounds.h <= box.y+box.h+1, fmt.tprintf("line %v, box %v", line.bounds, box))

	middle := box.y+box.h/2
	at, at_ok := text_node_hit_test(&rt, ids[0], box.x+box.w-1, middle)
	testing.expect(t, at_ok && at.byte == len("Volume"), "a pointer after the last letter selects its end")
	for y in ([2]f32{row_bounds.y+1, row_bounds.y+row_bounds.h-1}) {
		position, ok := text_node_hit_test(&rt, ids[0], box.x+box.w-1, y)
		testing.expectf(t, ok && position == at, "y=%.0f selects %v, wanted %v", y, position, at)
	}
	caret := text_node_caret_geometry(&rt, ids[0], at)
	testing.expect(t, caret.valid && caret.rect.y >= box.y-1 && caret.rect.y+caret.rect.h <= box.y+box.h+1, "the caret stands in the centred line")
}
