#+build !js
package alicorn

import "core:slice"
import "core:testing"
import runa "../third_party/Runa"

// The rupee sign is in the bundled UI face and not in the monospace one, so
// monospace text falls back for it.
FALLBACK_SIGN :: "₹"

// Adds the UI face as the monospace fallback. A smaller units-per-em enlarges
// its outlines and its line box alike, like a script taller than the primary.
@(private="file")
line_box_fallback_add :: proc(t: ^testing.T, rt: ^Runtime, units_per_em: u16) -> bool {
	if !testing.expect(t, text_engine_load_default_fonts(rt), "built-in faces should load") { return false }
	data := slice.clone(DEFAULT_UI_FONT_DATA)
	defer delete(data)
	for table in 0..<int(data[4])<<8|int(data[5]) {
		record := data[12+table*16:][:16]
		if string(record[:4]) != "head" { continue }
		head := int(record[8])<<24|int(record[9])<<16|int(record[10])<<8|int(record[11])
		data[head+18], data[head+19] = u8(units_per_em>>8), u8(units_per_em)
	}
	face := font_face_load(rt, font_file_load_bytes(rt, data), 0)
	return testing.expect(t, face != 0 && font_face_add_fallback(rt, .Monospace, face), "the fallback face should load")
}

@(private="file")
line_box_run :: proc(t: ^testing.T, rt: ^Runtime, value: string) -> Text_Run {
	run, ok := text_run_build(&rt.text_engine, value, 16, font_role=.Monospace)
	testing.expectf(t, ok, "%q should shape", value)
	return run
}

@(test)
test_fallback_glyphs_do_not_move_the_line_they_are_in :: proc(t: ^testing.T) {
	for units_per_em in ([3]u16{2000, 1000, 500}) {
		rt := new_runtime({0, 0, 400, 200})
		defer destroy_runtime(&rt)
		if !line_box_fallback_add(t, &rt, units_per_em) { return }
		plain := line_box_run(t, &rt, "Open")
		defer text_run_destroy(&plain)
		// Alone, a fallback glyph still sits in the primary face's line box.
		for value in ([3]string{"Open " + FALLBACK_SIGN, FALLBACK_SIGN + " Open", FALLBACK_SIGN}) {
			run := line_box_run(t, &rt, value)
			defer text_run_destroy(&run)
			testing.expect_value(t, run.font_source, Text_Font_Source.Fallback)
			testing.expect_value(t, run.height, plain.height)
			testing.expect_value(t, run.lines[0].baseline, plain.lines[0].baseline)
			for glyph in run.glyphs { testing.expect_value(t, glyph.y, plain.glyphs[0].y) }
		}
	}
}

@(test)
test_only_fallback_ink_that_would_collide_separates_lines :: proc(t: ^testing.T) {
	VALUE :: "gyp\n" + FALLBACK_SIGN + "\nOpen\nOpen"
	for units_per_em in ([2]u16{1000, 500}) {
		rt := new_runtime({0, 0, 400, 200})
		defer destroy_runtime(&rt)
		if !line_box_fallback_add(t, &rt, units_per_em) { return }
		plain := line_box_run(t, &rt, "gyp\nR\nOpen\nOpen")
		defer text_run_destroy(&plain)
		run := line_box_run(t, &rt, VALUE)
		defer text_run_destroy(&run)
		if !testing.expect(t, len(run.lines) == 4 && len(plain.lines) == 4) { return }
		total: f32
		previous_bottom := f32(-1000)
		outline: runa.Outline
		defer { delete(outline.points); delete(outline.contour_ends) }
		for line, index in run.lines {
			testing.expectf(t, abs(line.y-total) < 0.001, "line %d starts at %v, not %v", index, line.y, total)
			testing.expect_value(t, line.baseline, plain.lines[index].baseline)
			total += line.height
			top, bottom := f32(1000), f32(-1000)
			for glyph in run.glyphs[line.glyph_start:line.glyph_end] {
				ascent, descent, inked := text_glyph_ink(&rt.text_engine, glyph.font_face, glyph.glyph_id, run.size, &outline)
				if !inked { continue }
				top, bottom = min(top, glyph.y-ascent), max(bottom, glyph.y+descent)
			}
			testing.expectf(t, top >= previous_bottom-0.01, "line %d starts at %.2f, above %.2f", index, top, previous_bottom)
			previous_bottom = bottom
		}
		testing.expectf(t, abs(run.height-total) < 0.001, "height %v is not the sum %v", run.height, total)
		// Ink that fits leaves the spacing even. Ink that does not moves only
		// the lines it touches.
		testing.expect_value(t, run.lines[0].height > plain.lines[0].height, units_per_em == 500)
		testing.expect_value(t, run.lines[2].height, plain.lines[2].height)
	}
}

@(test)
test_fallback_ink_above_a_fitting_box_is_painted :: proc(t: ^testing.T) {
	rt := new_runtime({0, 0, 400, 200})
	defer destroy_runtime(&rt)
	if !line_box_fallback_add(t, &rt, 500) { return }
	invalidate_root(&rt, "fallback clip")
	ui, build := begin_frame(&rt)
	if !testing.expect(t, build) { return }
	container_begin(&ui, .Root, key="root", style=layout_style(.Column, width=400, height=200, padding=40, gap=40, align=.Start))
	fits := text(&ui, FALLBACK_SIGN, key="fits", font=.Monospace, text_style=Text_Style{overflow=.Ellipsis})
	short := text(&ui, FALLBACK_SIGN, key="short", font=.Monospace, style=layout_style(height=8), text_style=Text_Style{overflow=.Clip})
	container_end(&ui)
	end_frame(&ui)
	for command in rt.display {
		if !paint_command_is_text(command) { continue }
		if command.owner == fits {
			testing.expect(t, command.clip.y < command.bounds.y-6, "marks above the line box should be painted")
			testing.expect_value(t, command.clip.w, command.bounds.w)
		}
		if command.owner == short { testing.expect_value(t, command.clip, command.bounds) }
	}
}
