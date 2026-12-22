#+build !js
package alicorn

import "core:math"
import "core:testing"
import runa "../third_party/Runa"

// Rows of a glyph's mask, from its bearing to the baseline, that hold more than
// a trace of ink.
@(private="file")
glyph_rows :: proc(t: ^testing.T, rt: ^Runtime, role: Font_Role, letter: string, size: f32) -> (rows: int, advance: f32) {
	run, ok := text_run_build(&rt.text_engine, letter, size, font_role=role)
	defer text_run_destroy(&run)
	if !testing.expect(t, ok && len(run.glyphs) == 1) { return }
	glyph := run.glyphs[0]
	slot, drawable, found := text_engine_glyph(&rt.text_engine, glyph.glyph_id, size, 0,
		font_role=role, font_source=glyph.font_source, font_weight=glyph.font_weight, italic=glyph.italic, face_id=glyph.font_face)
	if !testing.expect(t, found && drawable) { return }
	view := runa.atlas_slot_view(slot)
	page, page_ok := runa.atlas_page_view(&rt.text_engine.atlas, view.Page_Index, view.Is_Color)
	if !testing.expect(t, page_ok) { return }
	left := int(math.round(view.UV_Rect[0]*f32(page.Width)))
	top := int(math.round(view.UV_Rect[1]*f32(page.Height)))
	for row in 0..<int(view.Px_Size[1]) {
		if int(view.Bearing[1])+row >= 0 { break }
		peak: u8
		for column in 0..<int(view.Px_Size[0]) { peak = max(peak, page.Pixels[(top+row)*int(page.Width)+left+column]) }
		if peak >= 32 { rows += 1 }
	}
	return rows, glyph.x_advance
}

@(test)
test_small_text_is_not_drawn_smaller_than_its_size :: proc(t: ^testing.T) {
	rt := new_runtime({0, 0, 200, 100})
	defer destroy_runtime(&rt)
	if !testing.expect(t, text_engine_load_default_fonts(&rt), "built-in faces should load") { return }
	Expected :: struct { size: f32, x, cap: int }
	expected := [?]Expected{{11, 6, 8}, {12, 6, 8}, {13, 7, 9}, {14, 7, 9}, {15, 8, 11}, {16, 8, 11}, {18, 9, 12}, {20, 10, 13}, {24, 12, 16},
		// From 20 px on, every zone rounds by itself.
		{26, 13, 17}, {32, 16, 21}, {48, 24, 32}}
	for role in ([2]Font_Role{.UI, .Monospace}) {
		_, unit := glyph_rows(t, &rt, role, "x", 1000)
		for want in expected {
			x, advance := glyph_rows(t, &rt, role, "x", want.size)
			capital, _ := glyph_rows(t, &rt, role, "H", want.size)
			testing.expectf(t, x == want.x && capital == want.cap, "%v %.0f px: x-height %d and capitals %d, expected %d and %d",
				role, want.size, x, capital, want.x, want.cap)
			testing.expectf(t, abs(advance-unit*want.size/1000) < 0.001, "%v %.0f px: fitting must not change the advance", role, want.size)
		}
		// Every physical size from 6 to 48 px that the common display scales reach.
		previous_x, previous_cap := 0, 0
		for quarter in 24..=192 {
			x, _ := glyph_rows(t, &rt, role, "x", f32(quarter)/4)
			capital, _ := glyph_rows(t, &rt, role, "H", f32(quarter)/4)
			testing.expectf(t, x >= previous_x && capital >= previous_cap, "%v %.2f px is smaller than the size below it", role, f32(quarter)/4)
			previous_x, previous_cap = x, capital
		}
	}
}
