#+build !js
package alicorn

import "core:testing"

// GPOS offsets point up and layout y points down, so a mark the font raises
// must end above the baseline position it would have without the offset. The
// bundled UI face raises both marks here over the ascender of their base.
@(test)
test_combining_marks_move_the_way_the_font_asks :: proc(t: ^testing.T) {
	rt := new_runtime({0, 0, 200, 100})
	defer destroy_runtime(&rt)
	if !testing.expect(t, text_engine_load_default_fonts(&rt), "built-in faces should load") { return }
	mark_y :: proc(t: ^testing.T, rt: ^Runtime, value: string) -> (y, baseline: f32) {
		run, ok := text_run_build(&rt.text_engine, value, 100)
		defer text_run_destroy(&run)
		if !testing.expect(t, ok && len(run.glyphs) == 2 && run.glyphs[1].glyph_id != 0, "base and mark should each be one glyph") { return }
		testing.expect_value(t, run.glyphs[0].y, run.lines[0].baseline)
		return run.glyphs[1].y, run.lines[0].baseline
	}
	dieresis, baseline := mark_y(t, &rt, "h\u0308")
	testing.expect_value(t, dieresis, baseline-30)
	acute, _ := mark_y(t, &rt, "l\u0301")
	testing.expect(t, acute < baseline, "a raised mark must not be drawn lower")
}
