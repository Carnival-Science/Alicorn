package alicorn_emoji

import "core:testing"
import alicorn "../runtime"
import runa "../third_party/Runa"

@(test)
test_twemoji_fallback_is_opt_in_idempotent_and_preferred :: proc(t: ^testing.T) {
	rt := alicorn.new_runtime(alicorn.Rect{0, 0, 640, 240})
	defer alicorn.destroy_runtime(&rt)
	initial_file_count := len(rt.text_engine.font_file_order)
	initial_face_count := len(rt.text_engine.font_face_order)
	testing.expect(t, load_twemoji_fallback(&rt), "the bundled Twemoji face should load through the public package")
	twemoji_file_count := len(rt.text_engine.font_file_order)
	twemoji_face_count := len(rt.text_engine.font_face_order)
	testing.expect(t, twemoji_file_count == initial_file_count + 1 && twemoji_face_count == initial_face_count + 1,
		"one shared Twemoji file and face should be registered before host defaults")
	if !alicorn.text_engine_load_default_fonts(&rt) {
		testing.expect(t, false, "the primary UI and monospace faces should load after app initialization")
		return
	}
	file_count := len(rt.text_engine.font_file_order)
	face_count := len(rt.text_engine.font_face_order)
	if !load_twemoji_fallback(&rt) { testing.expect(t, false, "loading the same optional face twice should be safe"); return }
	testing.expect(t, len(rt.text_engine.font_file_order) == file_count && len(rt.text_engine.font_face_order) == face_count,
		"repeated initialization should not duplicate the embedded bytes or parsed face")
	face_id := alicorn.Font_Face_ID(0)
	for id in rt.text_engine.font_face_order {
		face, found := alicorn.text_engine_font_face(&rt.text_engine, id)
		if found && face != nil && face.file != 0 {
			font_file, file_found := rt.text_engine.font_files[face.file]
			if file_found && font_file.hash == alicorn.text_font_bytes_hash(TWEMOJI_FONT_DATA) { face_id = id; break }
		}
	}
	face, face_found := alicorn.text_engine_font_face(&rt.text_engine, face_id)
	ui_stack := alicorn.text_engine_font_stack(&rt.text_engine, .UI, context.temp_allocator)
	mono_stack := alicorn.text_engine_font_stack(&rt.text_engine, .Monospace, context.temp_allocator)
	testing.expect(t, face_found && face != nil && face_id != 0 &&
		len(ui_stack) > 1 && ui_stack[1] == &face.font &&
		len(mono_stack) > 1 && mono_stack[1] == &face.font,
		"the opt-in emoji face should precede host fallbacks in both text roles")
	testing.expect(t, len(rt.text_engine.fallback_faces_by_role[alicorn.text_font_role_index(.UI)].ids) == 1 &&
		len(rt.text_engine.fallback_faces_by_role[alicorn.text_font_role_index(.Monospace)].ids) == 1,
		"the shared face should be registered once in each role")
}

@(test)
test_twemoji_rasterizes_multicolor_glyphs_from_both_roles :: proc(t: ^testing.T) {
	rt := alicorn.new_runtime(alicorn.Rect{0, 0, 640, 240})
	defer alicorn.destroy_runtime(&rt)
	if !alicorn.text_engine_load_default_fonts(&rt) || !load_twemoji_fallback(&rt) {
		testing.expect(t, false, "the deterministic Twemoji fixture should initialize")
		return
	}

	roles: [2]alicorn.Font_Role = {.UI, .Monospace}
	for role in roles {
		run, ok := alicorn.text_run_build(
			&rt.text_engine,
			"😀",
			32,
			editable=true,
			font_role=role,
			allocator=context.allocator,
		)
		if !ok {
			testing.expect(t, false, "emoji should shape in editable UI and monospace text")
			continue
		}
		color_glyphs := 0
		for glyph in run.glyphs {
			font, _, _, _, _, font_found := alicorn.text_engine_font_for_face_id(&rt.text_engine, glyph.font_face)
			if !font_found || font == nil || !runa.font_has_color_layers(font, glyph.glyph_id) { continue }
			slot, drawable, glyph_ok := alicorn.text_engine_glyph(
				&rt.text_engine,
				glyph.glyph_id,
				32,
				font_role=role,
				font_source=glyph.font_source,
				font_weight=glyph.font_weight,
				italic=glyph.italic,
				face_id=glyph.font_face,
			)
			if !glyph_ok || !drawable || !slot.is_color { continue }
			color_glyphs += 1
			view, view_ok := runa.atlas_page_view(&rt.text_engine.atlas, slot.page_index, true)
			if !view_ok { continue }
			x0 := int(slot.uv_rect[0] * f32(view.Width) + 0.5)
			y0 := int(slot.uv_rect[1] * f32(view.Height) + 0.5)
			colors := make(map[[3]u8]struct{}, allocator=context.temp_allocator)
			defer delete(colors)
			for y in 0..<int(slot.px_size[1]) {
				for x in 0..<int(slot.px_size[0]) {
					pixel := ((y0 + y) * int(view.Width) + x0 + x) * 4
					if pixel < 0 || pixel+3 >= len(view.Pixels) || view.Pixels[pixel+3] == 0 { continue }
					colors[[3]u8{view.Pixels[pixel], view.Pixels[pixel+1], view.Pixels[pixel+2]}] = {}
				}
			}
			testing.expect(t, len(colors) > 3,
				"the emoji atlas slot should contain embedded artwork colors, not a monochrome mask")
		}
		testing.expect(t, color_glyphs == 1,
			"a basic emoji should resolve to one color glyph for each font role")
		alicorn.text_run_destroy(&run)
	}
}

@(test)
test_twemoji_sequences_keep_original_text_and_grapheme_carets :: proc(t: ^testing.T) {
	rt := alicorn.new_runtime(alicorn.Rect{0, 0, 240, 160})
	defer alicorn.destroy_runtime(&rt)
	if !alicorn.text_engine_load_default_fonts(&rt) || !load_twemoji_fallback(&rt) {
		testing.expect(t, false, "the deterministic Twemoji fixture should initialize")
		return
	}

	sequences := [10]string{
		"😀",
		"👋🏽",
		"👨‍👩‍👧‍👦",
		"👩‍💻",
		"🇺🇸",
		"1️⃣",
		"❤️",
		"♥︎",
		"🏳️‍🌈",
		"❤️‍🔥",
	}
	edit_modes := [2]bool{false, true}
	for sequence in sequences {
		for editable in edit_modes {
			run, ok := alicorn.text_run_build(
				&rt.text_engine,
				sequence,
				24,
				max_width=32,
				editable=editable,
				allocator=context.allocator,
			)
			if !ok {
				testing.expect(t, false, "emoji sequences should shape in both display and editing modes")
				continue
			}
			if run.value != sequence || len(run.lines) == 0 || len(run.glyphs) == 0 {
				testing.expect(t, false, "shaping must preserve the source Unicode sequence and yield drawable text")
			}
			for byte in 1..<len(sequence) {
				position := alicorn.text_position_normalize(&run, alicorn.Text_Position{byte, .Leading})
				if position.byte > 0 && position.byte < len(sequence) {
					testing.expect(t, false, "caret normalization must not place a caret inside an emoji grapheme")
					break
				}
			}
			color_glyphs := 0
			for glyph in run.glyphs {
				font, _, _, _, _, found := alicorn.text_engine_font_for_face_id(&rt.text_engine, glyph.font_face)
				if found && font != nil && runa.font_has_color_layers(font, glyph.glyph_id) { color_glyphs += 1 }
			}
			if sequence == "♥︎" {
				// Text presentation can select a monochrome face when one is available;
				// this package promises no replacement of the original Unicode bytes.
			} else {
				testing.expect(t, color_glyphs == 1,
					"supported RGI emoji sequences should shape to one Twemoji color glyph, including while editing")
			}
			alicorn.text_run_destroy(&run)
		}
	}

	mixed := "Hello 🌍 日本語"
	run, ok := alicorn.text_run_build(&rt.text_engine, mixed, 18, max_width=72, editable=true, allocator=context.allocator)
	if ok {
		defer alicorn.text_run_destroy(&run)
		testing.expect(t, run.value == mixed && len(run.lines) > 1,
			"mixed Latin, emoji, and CJK source text should survive wrapped layout unchanged")
	} else {
		testing.expect(t, false, "mixed Unicode text should remain layoutable with the emoji fallback installed")
	}
}
