#+build !js
package alicorn

import "core:testing"
import "core:time"

LONG_LINE_FONT :: #load("../assets/fonts/AtkinsonHyperlegibleMono-Variable.ttf")

// Editors shape a line and ask for its caret on every key. Work that compares
// each character with every other one takes many seconds at this length, and
// linear work takes well under one, so the limit does not depend on the machine.
@(test)
test_a_long_line_is_shaped_and_measured_in_linear_time :: proc(t: ^testing.T) {
	LENGTH :: 60_000
	rt := new_runtime(Rect{0, 0, 800, 600})
	defer destroy_runtime(&rt)
	if !testing.expect(t, text_engine_load_font(&rt.text_engine, LONG_LINE_FONT), "the fixture font should load") { return }
	value := make([]u8, LENGTH)
	defer delete(value)
	for &b, i in value { b = u8('a' + i%26) }
	// A tab makes the run keep a source span for each character.
	value[LENGTH/2] = '\t'

	start := time.tick_now()
	run, ok := text_run_build(&rt.text_engine, string(value), 14, editable=true)
	defer text_run_destroy(&run)
	if !testing.expect(t, ok && len(run.glyphs) == LENGTH, "every character should have a glyph") { return }
	caret := text_run_caret_geometry(&run, {LENGTH-1, .Leading})
	hit := text_run_hit_test(&run, run.width+10, 1)
	elapsed := time.tick_since(start)

	last := run.glyphs[LENGTH-1]
	testing.expect_value(t, last.cluster_start, LENGTH-1)
	testing.expect_value(t, last.cluster_end, LENGTH)
	testing.expect(t, caret.valid)
	testing.expect_value(t, caret.rect.x, last.x)
	testing.expect_value(t, hit, Text_Position{LENGTH, .Trailing})
	testing.expectf(t, elapsed < 3*time.Second, "shaping and measuring %d characters took %v", LENGTH, elapsed)
}
