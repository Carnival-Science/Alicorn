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
