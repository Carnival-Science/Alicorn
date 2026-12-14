package alicorn_emoji

import "core:mem"
import "core:testing"
import alicorn "../runtime"
import runa "../third_party/Runa"

Emoji_Test_Sequence :: struct {
	sequence: string,
	base: rune,
}

emoji_bytes_match :: proc(data: []u8) -> bool {
	return len(data) == len(TWEMOJI_FONT_DATA) && mem.compare(data, TWEMOJI_FONT_DATA) == 0
}

emoji_twemoji_face_id :: proc(rt: ^alicorn.Runtime) -> alicorn.Font_Face_ID {
	if rt == nil { return 0 }
	for id in rt.text_engine.font_face_order {
		face, found := alicorn.text_engine_font_face(&rt.text_engine, id)
		if !found || face == nil || face.file == 0 { continue }
		font_file, file_found := rt.text_engine.font_files[face.file]
		if file_found && emoji_bytes_match(font_file.data) { return id }
	}
	return 0
}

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
			if file_found && emoji_bytes_match(font_file.data) { face_id = id; break }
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

	sequences := [11]string{
		"😀",
		"👋🏽",
		"👨‍👩‍👧‍👦",
		"👩‍💻",
		"🇺🇸",
		"1️⃣",
		"❤️",
		"♥︎",
		"©︎",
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
			if sequence == "♥︎" || sequence == "©︎" {
				primary_face := rt.text_engine.primary_face_ids[.UI]
				base := rune('♥')
				if sequence == "©︎" { base = '©' }
				primary_text_glyph := runa.font_lookup_glyph(&rt.text_engine.font, base)
				all_primary_monochrome := len(run.glyphs) > 0
				for glyph in run.glyphs {
					font, _, _, _, _, found := alicorn.text_engine_font_for_face_id(&rt.text_engine, glyph.font_face)
					if !found || font == nil || glyph.font_face != primary_face || runa.font_has_color_layers(font, glyph.glyph_id) {
						all_primary_monochrome = false
					}
				}
				if primary_text_glyph != 0 {
					testing.expect(t, all_primary_monochrome && run.glyphs[0].glyph_id == primary_text_glyph && color_glyphs == 0,
						"VS15 should keep a primary-covered symbol on the monochrome face")
				} else {
					testing.expect(t, color_glyphs == 1,
						"when no monochrome face covers the VS15 symbol, preserve it as one fallback grapheme")
				}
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

@(test)
test_late_preferred_emoji_fallback_matches_fresh_runtime :: proc(t: ^testing.T) {
	late_rt := alicorn.new_runtime(alicorn.Rect{0, 0, 240, 160})
	defer alicorn.destroy_runtime(&late_rt)
	if !alicorn.text_engine_load_default_fonts(&late_rt) {
		testing.expect(t, false, "the late-registration fixture should load default fonts")
		return
	}

	// Choose an emoji-presentation sequence whose base is already supported by
	// the primary monochrome face. Before Twemoji is registered, shaping is
	// therefore resolved; after it is prepended, Runa should select its color
	// glyph. This exercises the precise cache invalidation boundary.
	font_file := alicorn.font_file_load_bytes(&late_rt, TWEMOJI_FONT_DATA)
	twemoji_face := alicorn.font_face_load(&late_rt, font_file, 0)
	face, face_found := alicorn.text_engine_font_face(&late_rt.text_engine, twemoji_face)
	if !face_found || face == nil {
		testing.expect(t, false, "the Twemoji face should load for candidate inspection")
		return
	}
	candidates := [?]Emoji_Test_Sequence{
		{sequence="❤️", base='❤'},
		{sequence="©️", base='©'},
		{sequence="®️", base='®'},
		{sequence="™️", base='™'},
	}
	sequence := ""
	for candidate in candidates {
		primary_glyph := runa.font_lookup_glyph(&late_rt.text_engine.font, candidate.base)
		twemoji_glyph := runa.font_lookup_glyph(&face.font, candidate.base)
		if primary_glyph == 0 || twemoji_glyph == 0 { continue }
		if !runa.font_has_color_layers(&late_rt.text_engine.font, primary_glyph) &&
			runa.font_has_color_layers(&face.font, twemoji_glyph) {
			sequence = candidate.sequence
			break
		}
	}
	if sequence == "" {
		testing.expect(t, false, "the fixture needs a VS16 sequence supported by both monochrome and color faces")
		return
	}

	before, before_ok := alicorn.text_run_build(&late_rt.text_engine, sequence, 24, editable=true, allocator=context.allocator)
	if !before_ok {
		testing.expect(t, false, "the primary font should shape the pre-registration sequence")
		return
	}
	defer alicorn.text_run_destroy(&before)
	primary_face := late_rt.text_engine.primary_face_ids[.UI]
	resolved_by_primary := len(before.glyphs) > 0 && before.font_generation&alicorn.TEXT_RUN_FALLBACK_GENERATION_MASK == 0
	for glyph in before.glyphs {
		if glyph.font_face != primary_face { resolved_by_primary = false }
	}
	testing.expect(t, resolved_by_primary,
		"the pre-registration sequence should be cached as a fully resolved primary-font run")

	if !load_twemoji_fallback(&late_rt) {
		testing.expect(t, false, "late Twemoji registration should succeed")
		return
	}
	testing.expect(t, !alicorn.text_run_font_generation_matches(&before, &late_rt.text_engine),
		"prepending a preferred face must stale an already-resolved retained run")

	late_after, late_after_ok := alicorn.text_run_build(&late_rt.text_engine, sequence, 24, editable=true, allocator=context.allocator)
	if !late_after_ok {
		testing.expect(t, false, "the re-shaped late-registration sequence should build")
		return
	}
	defer alicorn.text_run_destroy(&late_after)
	late_twemoji_id := emoji_twemoji_face_id(&late_rt)
	late_uses_twemoji := len(late_after.glyphs) == 1 && late_after.glyphs[0].font_face == late_twemoji_id

	fresh_rt := alicorn.new_runtime(alicorn.Rect{0, 0, 240, 160})
	defer alicorn.destroy_runtime(&fresh_rt)
	if !alicorn.text_engine_load_default_fonts(&fresh_rt) || !load_twemoji_fallback(&fresh_rt) {
		testing.expect(t, false, "the fresh-runtime oracle should load the same font stack")
		return
	}
	fresh, fresh_ok := alicorn.text_run_build(&fresh_rt.text_engine, sequence, 24, editable=true, allocator=context.allocator)
	if !fresh_ok {
		testing.expect(t, false, "the fresh-runtime oracle should shape the sequence")
		return
	}
	defer alicorn.text_run_destroy(&fresh)
	fresh_twemoji_id := emoji_twemoji_face_id(&fresh_rt)
	fresh_uses_twemoji := len(fresh.glyphs) == 1 && fresh.glyphs[0].font_face == fresh_twemoji_id
	testing.expect(t, late_uses_twemoji && fresh_uses_twemoji &&
		late_after.value == fresh.value && late_after.width == fresh.width && late_after.height == fresh.height,
		"late fallback registration should produce the same color-glyph presentation as a fresh Runtime")
}
