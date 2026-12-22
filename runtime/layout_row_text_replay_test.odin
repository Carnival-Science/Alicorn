#+build !js

package alicorn

import "core:fmt"
import "core:testing"

// An auto-width text leaf in a fit-content Row is sized from its own natural
// width: the Row measures it unbounded, then assigns it that width. When the
// text changes, retained dirty measurement must not replay the width assigned
// to the previous string. Replaying it shaped a wider string at the narrower
// width; the wrapped run then became the leaf's next "natural" size, so the
// caption stayed broken across lines (found by the Control Gallery's knob
// captions, which centre a changing value under a fixed-width column).

ROW_TEXT_REPLAY_FONT :: #load("../assets/fonts/AtkinsonHyperlegibleNext-Variable.ttf")
ROW_TEXT_REPLAY_MONO_FONT :: #load("../assets/fonts/AtkinsonHyperlegibleMono-Variable.ttf")

Layout_Row_Text_Replay_Nodes :: struct {
	column, row, text: Node_ID,
}

layout_row_text_replay_describe :: proc(rt: ^Runtime, value: string, column_width: f32, font: Font_Role, tail: f32 = 10) -> Layout_Row_Text_Replay_Nodes {
	invalidate_root(rt, "row text replay fixture")
	ui, build := begin_frame(rt)
	if !build { return {} }
	ids: Layout_Row_Text_Replay_Nodes
	container_begin(&ui, .Root, key=key_string("row-text-replay-root"), style=layout_style(.Column, width=320, height=200))
	container_begin(&ui, .Container, key=key_string("row-text-replay-backdrop"),
		style=layout_style(.Column, width=-1, height=160, padding=10))
	container_begin(&ui, .Container, key=key_string("row-text-replay-card"),
		style=layout_style(.Column, width=-1, height=LAYOUT_SIZE_FIT_CONTENT, padding=12, gap=8))
	container_begin(&ui, .Container, key=key_string("row-text-replay-panel"),
		style=layout_style(.Row, width=-1, height=LAYOUT_SIZE_FIT_CONTENT, align=.Start, justify=.Space_Around))
	ids.column = container_begin(&ui, .Container, key=key_string("row-text-replay-column"),
		style=layout_style(.Column, width=column_width, height=LAYOUT_SIZE_FIT_CONTENT, gap=6, align=.Center))
	container_begin(&ui, .Container, key=key_string("row-text-replay-knob"), style=layout_style(.Column, width=40, height=40))
	container_end(&ui)
	ids.row = container_begin(&ui, .Container, key=key_string("row-text-replay-row"),
		style=layout_style(.Row, width=-1, height=LAYOUT_SIZE_FIT_CONTENT, justify=.Center))
	ids.text = text(&ui, value, key=key_string("row-text-replay-value"), font=font)
	container_end(&ui) // row
	container_end(&ui) // column
	container_end(&ui) // panel
	// A sibling below the panel: changing its height remeasures the card's
	// content without moving the panel, so the Row is not laid out again.
	container_begin(&ui, .Container, key=key_string("row-text-replay-tail"), style=layout_style(.Column, width=-1, height=tail))
	container_end(&ui)
	container_end(&ui)
	container_end(&ui)
	container_end(&ui)
	end_frame(&ui)
	return ids
}

@(test)
test_row_text_leaf_does_not_replay_previous_content_width :: proc(t: ^testing.T) {
	// Each value is narrower or wider than the one before it. A narrower value
	// leaves its natural width as the leaf's retained width; the next, wider
	// value must not be shaped at that width.
	values := [?]string{"440 Hz", "490 Hz", "530 Hz", "580 Hz", "620 Hz", "0°", "10°", "100°", "5°", "0.75", "0.06", "1.00"}
	for font in ([2]Font_Role{.UI, .Monospace}) {
		rt := new_runtime(Rect{0, 0, 320, 200})
		defer destroy_runtime(&rt)
		_ = text_engine_load_font(&rt.text_engine, ROW_TEXT_REPLAY_FONT)
		_ = font_load_bytes(&rt, .Monospace, ROW_TEXT_REPLAY_MONO_FONT)
		for value in values {
			ids := layout_row_text_replay_describe(&rt, value, 58, font)
			ids = layout_row_text_replay_describe(&rt, value, 58, font, tail=12)
			label := fmt.tprintf("%v %q", font, value)
			testing.expectf(t, text_node_line_count(&rt, ids.text) == 1,
				"%s should stay on one line, got %d at width %.2f", label, text_node_line_count(&rt, ids.text), rt.nodes[ids.text].bounds.w)

			fresh := new_runtime(Rect{0, 0, 320, 200})
			_ = text_engine_load_font(&fresh.text_engine, ROW_TEXT_REPLAY_FONT)
			_ = font_load_bytes(&fresh, .Monospace, ROW_TEXT_REPLAY_MONO_FONT)
			fresh_ids := layout_row_text_replay_describe(&fresh, value, 58, font, tail=12)
			testing.expectf(t, layout_composition_test_geometry_matches(&rt, &fresh),
				"%s must match a fresh runtime: retained text %v, fresh text %v",
				label, rt.nodes[ids.text].bounds, fresh.nodes[fresh_ids.text].bounds)
			destroy_runtime(&fresh)
		}
	}
}

// The replay rule applies only where a Row derives a text leaf's width from the
// leaf's own content. Every other width source must survive a text change:
// authored minimum and maximum widths, an explicit width, a width allocated by
// grow, and a positioned child's Fill_Available width (its owner is a Row, but
// the width comes from the placement, not the Row's flow).
Layout_Row_Text_Boundary_Nodes :: struct {
	max_text, min_text, fixed_text, grow_text, positioned_text: Node_ID,
}

layout_row_text_boundary_describe :: proc(rt: ^Runtime, value: string, tail: f32) -> Layout_Row_Text_Boundary_Nodes {
	invalidate_root(rt, "row text replay boundary fixture")
	ui, build := begin_frame(rt)
	if !build { return {} }
	ids: Layout_Row_Text_Boundary_Nodes
	container_begin(&ui, .Root, key=key_string("row-text-boundary-root"), style=layout_style(.Column, width=420, height=300))
	container_begin(&ui, .Container, key=key_string("row-text-boundary-card"),
		style=layout_style(.Column, width=-1, height=LAYOUT_SIZE_FIT_CONTENT, padding=8, gap=6))
	container_begin(&ui, .Container, key=key_string("row-text-boundary-row"),
		style=layout_style(.Row, width=-1, height=LAYOUT_SIZE_FIT_CONTENT, gap=8, align=.Start))
	ids.max_text = text(&ui, value, key=key_string("row-text-boundary-max"), style=layout_style(max_width=36))
	ids.min_text = text(&ui, value, key=key_string("row-text-boundary-min"), style=layout_style(min_width=70))
	ids.fixed_text = text(&ui, value, key=key_string("row-text-boundary-fixed"), style=layout_style(width=40))
	container_begin(&ui, .Container, key=key_string("row-text-boundary-grow-row"),
		style=layout_style(.Row, width=60, height=LAYOUT_SIZE_FIT_CONTENT))
	ids.grow_text = text(&ui, value, key=key_string("row-text-boundary-grow"), style=layout_style(grow=1))
	container_end(&ui)
	container_begin(&ui, .Container, key=key_string("row-text-boundary-positioned-row"),
		style=layout_style(.Row, width=64, height=48))
	ids.positioned_text = text(&ui, value, key=key_string("row-text-boundary-positioned"))
	_ = position_child(&ui, ids.positioned_text, positioned(4, 2, width_mode=.Fill_Available))
	container_end(&ui)
	container_end(&ui)
	// A sibling below the row: changing it remeasures the card without moving
	// the row, so retained constraints are what the next text change replays.
	container_begin(&ui, .Container, key=key_string("row-text-boundary-tail"), style=layout_style(.Column, width=-1, height=tail))
	container_end(&ui)
	container_end(&ui)
	container_end(&ui)
	end_frame(&ui)
	return ids
}

@(test)
test_row_text_replay_keeps_authored_allocated_and_positioned_widths :: proc(t: ^testing.T) {
	values := [?]string{"0.5", "1040 Hz", "7", "a much longer value 1760 Hz", "440 Hz", "100°", "wide wide wide wide"}
	rt := new_runtime(Rect{0, 0, 420, 300})
	defer destroy_runtime(&rt)
	_ = text_engine_load_font(&rt.text_engine, ROW_TEXT_REPLAY_FONT)
	for value in values {
		ids := layout_row_text_boundary_describe(&rt, value, 10)
		ids = layout_row_text_boundary_describe(&rt, value, 12)

		fresh := new_runtime(Rect{0, 0, 420, 300})
		_ = text_engine_load_font(&fresh.text_engine, ROW_TEXT_REPLAY_FONT)
		fresh_ids := layout_row_text_boundary_describe(&fresh, value, 12)
		testing.expectf(t, layout_composition_test_geometry_matches(&rt, &fresh),
			"%q must match a fresh runtime", value)
		pairs := [5][2]Node_ID{
			{ids.max_text, fresh_ids.max_text}, {ids.min_text, fresh_ids.min_text},
			{ids.fixed_text, fresh_ids.fixed_text}, {ids.grow_text, fresh_ids.grow_text},
			{ids.positioned_text, fresh_ids.positioned_text},
		}
		names := [5]string{"max_width", "min_width", "explicit width", "grow", "positioned Fill_Available"}
		for pair, index in pairs {
			retained, fresh_node := rt.nodes[pair[0]], fresh.nodes[pair[1]]
			testing.expectf(t, retained.bounds == fresh_node.bounds &&
				text_node_line_count(&rt, pair[0]) == text_node_line_count(&fresh, pair[1]),
				"%s text %q: retained %v (%d lines), fresh %v (%d lines)", names[index], value,
				retained.bounds, text_node_line_count(&rt, pair[0]), fresh_node.bounds, text_node_line_count(&fresh, pair[1]))
		}
		testing.expectf(t, rt.nodes[ids.max_text].bounds.w <= 36.01, "max_width text %q exceeded 36: %.2f", value, rt.nodes[ids.max_text].bounds.w)
		testing.expectf(t, rt.nodes[ids.min_text].bounds.w >= 69.99, "min_width text %q narrower than 70: %.2f", value, rt.nodes[ids.min_text].bounds.w)
		testing.expectf(t, rt.nodes[ids.fixed_text].bounds.w == 40, "explicit-width text %q is %.2f wide", value, rt.nodes[ids.fixed_text].bounds.w)
		testing.expectf(t, rt.nodes[ids.grow_text].bounds.w <= 60.01, "grow text %q exceeded its 60-unit row: %.2f", value, rt.nodes[ids.grow_text].bounds.w)
		testing.expectf(t, rt.nodes[ids.positioned_text].bounds.w <= 60.01, "positioned text %q exceeded its fill width: %.2f", value, rt.nodes[ids.positioned_text].bounds.w)
		destroy_runtime(&fresh)
	}
}

@(private="file")
layout_compressible_row_describe :: proc(rt: ^Runtime, value: string, grow: f32) -> [2]Node_ID {
	ids: [2]Node_ID
	invalidate_root(rt, "test changes a compressible label")
	ui, ready := begin_frame(rt)
	if !ready { return ids }
	container_begin(&ui, .Root, key=1)
	container_begin(&ui, .Container, key=2, style=Layout_Style{direction=.Row, width=160, height=24, max_width=-1, max_height=-1, gap=8})
	label_style := Layout_Style{width=-1, height=-1, max_width=-1, max_height=-1, compress_weight=1, grow=grow}
	ids[0] = text(&ui, value, key=3, style=label_style, text_style=Text_Style{overflow=.Ellipsis})
	label_style.grow = 0
	ids[1] = text(&ui, "a neighbour that gives way", key=4, style=label_style, text_style=Text_Style{overflow=.Ellipsis})
	container_end(&ui)
	container_end(&ui)
	end_frame(&ui)
	return ids
}

@(test)
test_compressible_row_text_follows_its_content :: proc(t: ^testing.T) {
	// Growing after being short, being cut, and shrinking again.
	values := [?]string{"Ln 1", "Ln 1345, Col 1", "a label far too long for the whole row it is in", "Ln 20000, Col 12", "Ln 2"}
	for grow in ([2]f32{0, 1}) {
		rt := new_runtime(Rect{0, 0, 420, 300})
		defer destroy_runtime(&rt)
		_ = text_engine_load_font(&rt.text_engine, ROW_TEXT_REPLAY_FONT)
		for value in values {
			ids := layout_compressible_row_describe(&rt, value, grow)
			fresh := new_runtime(Rect{0, 0, 420, 300})
			defer destroy_runtime(&fresh)
			_ = text_engine_load_font(&fresh.text_engine, ROW_TEXT_REPLAY_FONT)
			fresh_ids := layout_compressible_row_describe(&fresh, value, grow)
			for id, index in ids {
				retained, expected := rt.nodes[id], fresh.nodes[fresh_ids[index]]
				if !testing.expect(t, retained != nil && expected != nil, "both labels are retained") { return }
				testing.expectf(t, retained.bounds == expected.bounds,
					"%q, grow %v, label %d: retained %v, fresh %v", value, grow, index, retained.bounds, expected.bounds)
			}
		}
	}
}
