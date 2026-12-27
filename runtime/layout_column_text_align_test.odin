#+build !js

package alicorn

import "core:fmt"
import "core:testing"

// A Column with .Center or .End places a text by its own width. Text with no
// width used to be as wide as the Column, so it drew at the left whatever the
// alignment. This is the horizontal counterpart of layout_row_text_align_test.

@(private="file")
COLUMN_WIDTH :: f32(300)
@(private="file")
COLUMN_LONG :: "a sentence much too long to fit across a column of this width, so it has to give way"

@(private="file")
Column_Text :: struct {
	value: string,
	style: Layout_Style,
	text_style: Text_Style,
}

@(private="file")
column_text :: proc(value: string, style := DEFAULT_STYLE, overflow := Text_Overflow.Wrap, size: f32 = 0) -> Column_Text {
	text_style := DEFAULT_TEXT_STYLE
	text_style.overflow = overflow
	if size > 0 { text_style.font_size = size }
	return {value, style, text_style}
}

@(private="file")
column_text_runtime :: proc() -> Runtime {
	rt := new_runtime(Rect{0, 0, 600, 400})
	_ = text_engine_load_font(&rt.text_engine, ROW_TEXT_ALIGN_FONT)
	return rt
}

// The Column sits right of a spacer, so an offset that forgets its origin fails.
@(private="file")
column_text_describe :: proc(
	rt: ^Runtime, texts: []Column_Text, align: Align, ids: []Node_ID,
	width := COLUMN_WIDTH, height: f32 = 380, padding: f32 = 0, direction := Writing_Direction.Inherit,
) -> (column: Node_ID) {
	invalidate_root(rt, "column text alignment fixture")
	ui, build := begin_frame(rt)
	if !build { return }
	container_begin(&ui, .Root, key=key_string("column-align-root"), style=layout_style(.Row, width=600, height=400))
	container_begin(&ui, .Container, key=key_string("column-align-spacer"), style=layout_style(.Column, width=10))
	container_end(&ui)
	style := layout_style(.Column, width=width, height=height, gap=4, align=align, padding=padding)
	style.options = layout_options_make(.Start, direction)
	column = container_begin(&ui, .Container, key=key_string("column-align-column"), style=style)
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
column_text_near :: proc(a, b: f32) -> bool { return abs(a-b) < 0.01 }

@(private="file")
column_text_left :: proc(bounds: Rect, width: f32, align: Align) -> f32 {
	#partial switch align {
	case .Center: return bounds.x+(bounds.w-width)/2
	case .End: return bounds.x+bounds.w-width
	}
	return bounds.x
}

@(test)
test_column_aligns_text_by_its_own_width :: proc(t: ^testing.T) {
	texts := []Column_Text{
		column_text("Volume"), column_text("a\nwider line\nb"), column_text("large", size=28), column_text(COLUMN_LONG),
		column_text(COLUMN_LONG, overflow=.Ellipsis), column_text("cut", overflow=.Ellipsis), column_text("grown", layout_style(grow=1)),
	}
	for align in ([2]Align{.Center, .End}) {
		rt := column_text_runtime()
		defer destroy_runtime(&rt)
		ids: [7]Node_ID
		column := column_text_describe(&rt, texts, align, ids[:])
		bounds := rt.nodes[column].bounds
		for id, index in ids {
			node := rt.nodes[id]
			// The widest line is the width, and never wider than the Column.
			width: f32
			for line in node.text_run.lines { width = maxf(width, line.width) }
			testing.expectf(t, width > 0 && width <= bounds.w+0.01 && column_text_near(node.bounds.w, width) &&
				column_text_near(node.bounds.x, column_text_left(bounds, width, align)),
				"%v text %d: box %v, widest line %.3f, column %v", align, index, node.bounds, width, bounds)
		}
		testing.expect(t, text_node_line_count(&rt, ids[3]) > 1, "long text still wraps at the column's width")
		testing.expect(t, text_node_line_count(&rt, ids[4]) == 1 && rt.nodes[ids[4]].text_run.source_value_override,
			"long text is still cut at the column's width")
		testing.expect(t, !rt.nodes[ids[5]].text_run.source_value_override, "text that fits is not cut")
	}
}

// Placement must not change how a text is shaped: the same lines and heights as
// in the Column it used to fill.
@(test)
test_column_alignment_keeps_wrapping_and_ellipsis :: proc(t: ^testing.T) {
	texts := []Column_Text{column_text(COLUMN_LONG), column_text(COLUMN_LONG, overflow=.Ellipsis), column_text(COLUMN_LONG, overflow=.Clip)}
	filled := column_text_runtime()
	defer destroy_runtime(&filled)
	filled_ids: [3]Node_ID
	_ = column_text_describe(&filled, texts, .Stretch, filled_ids[:], padding=9)
	for align in ([2]Align{.Center, .End}) {
		rt := column_text_runtime()
		defer destroy_runtime(&rt)
		ids: [3]Node_ID
		column := column_text_describe(&rt, texts, align, ids[:], padding=9)
		for id, index in ids {
			a, b := rt.nodes[id], filled.nodes[filled_ids[index]]
			testing.expectf(t, a.text_run.value == b.text_run.value && len(a.text_run.lines) == len(b.text_run.lines) &&
				a.text_run.width == b.text_run.width && a.bounds.h == b.bounds.h && a.bounds.y == b.bounds.y,
				"%v text %d shaped %q (%v), filled %q (%v)", align, index, a.text_run.value, a.bounds, b.text_run.value, b.bounds)
			inner := rt.nodes[column].bounds
			testing.expect(t, a.bounds.x >= inner.x+9-0.01 && a.bounds.x+a.bounds.w <= inner.x+inner.w-9+0.01, "the text stays inside the padding")
		}
	}
}

@(test)
test_column_keeps_authored_text_widths :: proc(t: ^testing.T) {
	for align in ([2]Align{.Center, .End}) {
		rt := column_text_runtime()
		defer destroy_runtime(&rt)
		ids: [3]Node_ID
		column := column_text_describe(&rt, {
			column_text("fixed", layout_style(width=120)),
			column_text("at least", layout_style(min_width=140)),
			column_text("at most this wide", layout_style(max_width=60), overflow=.Ellipsis),
		}, align, ids[:])
		bounds := rt.nodes[column].bounds
		widths := [3]f32{120, 140, rt.nodes[ids[2]].text_run.width}
		testing.expect(t, widths[2] <= 60.01 && rt.nodes[ids[2]].text_run.source_value_override, "the maximum width still cuts the text")
		for width, index in widths {
			got := rt.nodes[ids[index]].bounds
			testing.expectf(t, column_text_near(got.w, width) && column_text_near(got.x, column_text_left(bounds, width, align)),
				"%v text %d: box %v, wanted width %.3f", align, index, got, width)
		}
	}
}

// The other alignments draw text at the left already, so its box, and the
// selection and accessibility bounds taken from it, keep the Column's width.
@(test)
test_column_text_still_fills_without_center_or_end :: proc(t: ^testing.T) {
	for align in ([3]Align{.Stretch, .Start, .Baseline}) {
		for direction in ([2]Writing_Direction{.Left_To_Right, .Right_To_Left}) {
			rt := column_text_runtime()
			defer destroy_runtime(&rt)
			ids: [1]Node_ID
			column := column_text_describe(&rt, {column_text("Volume")}, align, ids[:], direction=direction)
			got, bounds := rt.nodes[ids[0]].bounds, rt.nodes[column].bounds
			testing.expectf(t, got.x == bounds.x && got.w == bounds.w, "%v %v: box %v, column %v", align, direction, got, bounds)
		}
	}
}

// .End is the trailing edge: the left one when writing runs right to left.
@(test)
test_column_text_end_follows_writing_direction :: proc(t: ^testing.T) {
	rt := column_text_runtime()
	defer destroy_runtime(&rt)
	invalidate_root(&rt, "right-to-left column")
	ui, build := begin_frame(&rt)
	if !build { return }
	style := layout_style(.Column, width=COLUMN_WIDTH, height=200, align=.End)
	style.options = layout_options_make(.Start, .Right_To_Left)
	column := container_begin(&ui, .Root, key=key_string("rtl"), style=style)
	label := text(&ui, "Volume", key=key_string("label"))
	box := container_begin(&ui, .Container, key=key_string("box"), style=layout_style(.Column, width=40, height=10))
	container_end(&ui)
	container_end(&ui)
	end_frame(&ui)
	testing.expectf(t, rt.nodes[label].bounds.x == rt.nodes[column].bounds.x && rt.nodes[label].bounds.x == rt.nodes[box].bounds.x &&
		column_text_near(rt.nodes[label].bounds.w, rt.nodes[label].text_run.width),
		"label %v should share the left edge of %v", rt.nodes[label].bounds, rt.nodes[box].bounds)
}

@(test)
test_column_centers_text_with_controls :: proc(t: ^testing.T) {
	for width in ([2]f32{COLUMN_WIDTH, LAYOUT_SIZE_FIT_CONTENT}) {
		rt := column_text_runtime()
		defer destroy_runtime(&rt)
		invalidate_root(&rt, "column text beside controls")
		ui, build := begin_frame(&rt)
		if !build { return }
		container_begin(&ui, .Root, key=key_string("controls-root"), style=layout_style(.Row, width=600, height=400))
		column := container_begin(&ui, .Container, key=key_string("column"), style=layout_style(.Column, width=width, height=LAYOUT_SIZE_FIT_CONTENT, gap=6, align=.Center))
		label := text(&ui, "Volume", key=key_string("label"))
		_ = button(&ui, "Mute", key="mute", style=layout_style(width=96, height=32))
		control := current_node_last_child(&ui)
		symbol := icon(&ui, .Check, key="icon", size=16)
		container_end(&ui)
		container_end(&ui)
		end_frame(&ui)
		middle :: proc(node: ^Node) -> f32 { return node.bounds.x+node.bounds.w/2 }
		wanted := middle(rt.nodes[column])
		testing.expect(t, column_text_near(rt.nodes[label].bounds.w, rt.nodes[label].text_run.width), "the label is as wide as its text")
		for id in ([3]Node_ID{label, control, symbol}) {
			testing.expectf(t, column_text_near(middle(rt.nodes[id]), wanted), "width %.0f: %v, wanted centre %.3f", width, rt.nodes[id].bounds, wanted)
		}
	}
}

// A changed text replays its retained measurement, and a sparse Column skips
// children it believes unmoved. Neither may keep the old width.
@(test)
test_column_text_change_matches_a_fresh_layout :: proc(t: ^testing.T) {
	values := [?]string{"one", "a wider line", "one", COLUMN_LONG, "", "one\nand another", "two"}
	for align in Align {
		for height in ([2]f32{380, LAYOUT_SIZE_FIT_CONTENT}) {
			for width in ([2]f32{COLUMN_WIDTH, LAYOUT_SIZE_FIT_CONTENT}) {
				rt := column_text_runtime()
				defer destroy_runtime(&rt)
				for value in values {
					texts := []Column_Text{
						column_text("still"), column_text(value), column_text(value, overflow=.Ellipsis), column_text("still", size=20),
					}
					ids, fresh_ids: [4]Node_ID
					_ = column_text_describe(&rt, texts, align, ids[:], width, height)
					fresh := column_text_runtime()
					_ = column_text_describe(&fresh, texts, align, fresh_ids[:], width, height)
					for id, index in ids {
						testing.expectf(t, rt.nodes[id].bounds == fresh.nodes[fresh_ids[index]].bounds,
							"%v %.0fx%.0f, %q, text %d: retained %v, fresh %v", align, width, height, value, index,
							rt.nodes[id].bounds, fresh.nodes[fresh_ids[index]].bounds)
					}
					testing.expect(t, layout_composition_test_geometry_matches(&rt, &fresh), fmt.tprintf("%v %q must match a fresh runtime", align, value))
					destroy_runtime(&fresh)
				}
			}
		}
	}
}

@(test)
test_column_realignment_and_resize_match_a_fresh_layout :: proc(t: ^testing.T) {
	rt := column_text_runtime()
	defer destroy_runtime(&rt)
	texts := []Column_Text{column_text("one"), column_text(COLUMN_LONG), column_text(COLUMN_LONG, overflow=.Ellipsis)}
	for align in ([?]Align{.Stretch, .Center, .Stretch, .End, .Start, .Center}) {
		for width in ([3]f32{300, 160, 420}) {
			ids, fresh_ids: [3]Node_ID
			_ = column_text_describe(&rt, texts, align, ids[:], width)
			fresh := column_text_runtime()
			defer destroy_runtime(&fresh)
			_ = column_text_describe(&fresh, texts, align, fresh_ids[:], width)
			testing.expectf(t, layout_composition_test_geometry_matches(&rt, &fresh), "%v at %.0f must match a fresh runtime", align, width)
		}
	}
}

// The content pass and the placement pass must ask for the same width, or an
// unchanged Column would measure its text again on every layout.
@(test)
test_centered_column_text_is_shaped_once :: proc(t: ^testing.T) {
	rt := column_text_runtime()
	defer destroy_runtime(&rt)
	texts := []Column_Text{column_text("Volume"), column_text(COLUMN_LONG)}
	ids: [2]Node_ID
	_ = column_text_describe(&rt, texts, .Center, ids[:], height=LAYOUT_SIZE_FIT_CONTENT)
	shaped := rt.stats.text_shape_requests
	_ = column_text_describe(&rt, texts, .Center, ids[:], height=LAYOUT_SIZE_FIT_CONTENT)
	testing.expectf(t, rt.stats.text_shape_requests == shaped, "an unchanged column shaped text again: %d, then %d", shaped, rt.stats.text_shape_requests)
}

@(test)
test_centered_column_text_bounds_agree :: proc(t: ^testing.T) {
	rt := column_text_runtime()
	defer destroy_runtime(&rt)
	ids: [1]Node_ID
	column := column_text_describe(&rt, {column_text("Volume")}, .Center, ids[:])
	box, bounds := layout_node_finalized_geometry(&rt, ids[0]).bounds, rt.nodes[column].bounds
	testing.expect(t, box.x > bounds.x && box.x+box.w < bounds.x+bounds.w, "the box sits inside the column")
	described: int
	for _, entity in rt.semantic_entities {
		if entity.node.visual_node != ids[0] { continue }
		described += 1
		testing.expectf(t, entity.node.bounds == box, "assistive technology sees %v, drawn %v", entity.node.bounds, box)
	}
	testing.expect(t, described > 0, "the text is described to assistive technology")
	middle := box.y+box.h/2
	first, first_ok := text_node_hit_test(&rt, ids[0], bounds.x+1, middle)
	last, last_ok := text_node_hit_test(&rt, ids[0], bounds.x+bounds.w-1, middle)
	testing.expect(t, first_ok && first.byte == 0 && last_ok && last.byte == len("Volume"), "a pointer beside the text selects its nearest end")
	caret := text_node_caret_geometry(&rt, ids[0], last)
	testing.expect(t, caret.valid && abs(caret.rect.x-(box.x+box.w)) <= 2, "the caret stands after the last letter")
	paint, painted := rt.nodes[ids[0]].paint[0], len(rt.nodes[ids[0]].paint) > 0
	testing.expect(t, painted && column_text_near(paint.bounds.x, rt.nodes[ids[0]].bounds.x), "the text is drawn at its box")
}
