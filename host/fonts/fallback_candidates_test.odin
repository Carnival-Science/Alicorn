#+build !js

// Per-need resolution over repository fonts, so these run the same way on every
// platform. The bundled UI face plays the primary; Twemoji is the color face and
// Newsreader, from the control gallery, the face that covers U+014B.
package alicorn_host_fonts

import "core:log"
import "core:mem"
import "core:os"
import "core:strings"
import "core:testing"
import alicorn "../../runtime"
import runa "../../third_party/Runa"

TEST_EMOJI_FONT :: #directory + "../../assets/fonts/emoji/Twemoji-17.0.3.ttf"
TEST_SERIF_FONT :: #directory + "../../examples/08_control_gallery/assets/fonts/newsreader/Newsreader-Variable.ttf"
TEST_MONO_FONT :: #directory + "../../assets/fonts/AtkinsonHyperlegibleMono-Variable.ttf"

// U+014B and U+2665 are missing from the bundled faces; the first is only in
// Newsreader and the second only in Twemoji.
TEST_SERIF_ONLY :: "ŋ"
TEST_EMOJI_ONLY :: "♥"

test_candidates :: proc() -> []Fallback_Candidate {
	list := make([]Fallback_Candidate, 2, context.temp_allocator)
	list[0] = Fallback_Candidate{rank=0, roles={.UI, .Monospace}, path=TEST_SERIF_FONT}
	list[1] = Fallback_Candidate{rank=1, roles={.UI, .Monospace}, path=TEST_EMOJI_FONT, color=true}
	return list
}

test_arm :: proc(rt: ^alicorn.Runtime, candidates: []Fallback_Candidate) -> bool {
	return alicorn.text_engine_load_default_fonts(rt) && arm_fallback_candidates(rt, candidates)
}

test_state :: proc(rt: ^alicorn.Runtime) -> ^Fallback_State {
	return (^Fallback_State)(rt.text_engine.system_fallback_context)
}

// shape reports the glyph count and how many of them are .notdef.
test_shape :: proc(rt: ^alicorn.Runtime, value: string) -> (glyphs, notdef: int, width: f32) {
	run, ok := alicorn.text_run_build(&rt.text_engine, value, 20, allocator=context.allocator)
	if !ok { return }
	defer alicorn.text_run_destroy(&run)
	for glyph in run.glyphs {
		glyphs += 1
		if glyph.glyph_id == 0 { notdef += 1 }
	}
	return glyphs, notdef, run.width
}

// The stack of one role as the sizes of the files behind it, which identify the
// faces independently of the order their IDs were handed out.
test_stack_files :: proc(rt: ^alicorn.Runtime, role: alicorn.Font_Role) -> []int {
	ids := rt.text_engine.fallback_faces_by_role[alicorn.text_font_role_index(role)].ids
	sizes := make([]int, len(ids), context.temp_allocator)
	for id, i in ids {
		face, found := alicorn.text_engine_font_face(&rt.text_engine, id)
		if found { sizes[i] = len(rt.text_engine.font_files[face.file].data) }
	}
	return sizes
}

test_fonts_present :: proc() -> bool {
	return os.exists(TEST_EMOJI_FONT) && os.exists(TEST_SERIF_FONT)
}

@(test)
test_per_need_reads_nothing_until_text_needs_a_face :: proc(t: ^testing.T) {
	if !test_fonts_present() { return }
	rt := alicorn.new_runtime(alicorn.Rect{0, 0, 320, 120})
	defer alicorn.destroy_runtime(&rt)
	if !testing.expect(t, test_arm(&rt, test_candidates()), "per-need resolution should arm") { return }

	_, notdef, _ := test_shape(&rt, "Hello, Alicorn — 123 ×")
	state := test_state(&rt)
	testing.expect(t, notdef == 0 && rt.text_engine.system_fallback_requests == 0 &&
		alicorn.text_engine_registered_font_face_count(&rt.text_engine) == 0 &&
		!state.candidates[0].probed && !state.candidates[1].probed,
		"text the bundled faces cover must not even probe a platform face")

	_, notdef, _ = test_shape(&rt, TEST_EMOJI_ONLY)
	testing.expect(t, notdef == 0, "the first run that needs a face must resolve in that same shaping call")
	testing.expect(t, state.candidates[1].status == .Loaded && state.candidates[0].status == .Unprobed &&
		alicorn.text_engine_registered_font_face_count(&rt.text_engine) == 1,
		"only the face that covers the missed cluster should be read")
	testing.expect(t, rt.text_engine.system_fallback_faces == 1 && rt.text_engine.system_fallback_max_ns > 0,
		"a load must record its count and cost")
}

@(test)
test_per_need_face_order_does_not_depend_on_text_order :: proc(t: ^testing.T) {
	if !test_fonts_present() { return }
	serif_first := alicorn.new_runtime(alicorn.Rect{0, 0, 320, 120})
	defer alicorn.destroy_runtime(&serif_first)
	emoji_first := alicorn.new_runtime(alicorn.Rect{0, 0, 320, 120})
	defer alicorn.destroy_runtime(&emoji_first)
	if !testing.expect(t, test_arm(&serif_first, test_candidates()) && test_arm(&emoji_first, test_candidates()),
		"both runtimes should arm") { return }

	_, _, _ = test_shape(&serif_first, TEST_SERIF_ONLY)
	_, _, _ = test_shape(&serif_first, TEST_EMOJI_ONLY)

	earlier, earlier_ok := alicorn.text_run_build(&emoji_first.text_engine, TEST_EMOJI_ONLY, 20, allocator=context.allocator)
	if !testing.expect(t, earlier_ok, "the emoji run should build") { return }
	defer alicorn.text_run_destroy(&earlier)
	_, _, _ = test_shape(&emoji_first, TEST_SERIF_ONLY)

	left := test_stack_files(&serif_first, .UI)
	right := test_stack_files(&emoji_first, .UI)
	testing.expect(t, len(left) == 2 && len(right) == 2 && left[0] == right[0] && left[1] == right[1],
		"faces must sit in rank order whichever text arrived first")
	testing.expect(t, !alicorn.text_run_font_generation_matches(&earlier, &emoji_first.text_engine),
		"inserting a face ahead of a loaded one must mark already resolved runs for reshaping")
}

@(test)
test_per_need_loads_the_general_face_first :: proc(t: ^testing.T) {
	if !test_fonts_present() { return }
	rt := alicorn.new_runtime(alicorn.Rect{0, 0, 320, 120})
	defer alicorn.destroy_runtime(&rt)
	candidates := test_candidates()
	candidates[0].general = true
	if !testing.expect(t, test_arm(&rt, candidates), "per-need resolution should arm") { return }
	_, _, _ = test_shape(&rt, TEST_EMOJI_ONLY)
	testing.expect(t, len(test_stack_files(&rt, .UI)) == 2 && test_state(&rt).candidates[0].status == .Loaded,
		"a general face is loaded ahead of the face a cluster asked for, so shared codepoints do not move")
}

@(test)
test_per_need_asks_once_about_uncovered_text :: proc(t: ^testing.T) {
	if !test_fonts_present() { return }
	rt := alicorn.new_runtime(alicorn.Rect{0, 0, 320, 120})
	defer alicorn.destroy_runtime(&rt)
	candidates := test_candidates()
	missing := make([]Fallback_Candidate, 3, context.temp_allocator)
	missing[0] = Fallback_Candidate{rank=0, roles={.UI}, path="/alicorn-font-that-does-not-exist.ttf"}
	copy(missing[1:], candidates)
	missing[1].rank, missing[2].rank = 1, 2
	if !testing.expect(t, test_arm(&rt, missing), "per-need resolution should arm") { return }

	glyphs, notdef, _ := test_shape(&rt, "日")
	requests := rt.text_engine.system_fallback_requests
	_, _, _ = test_shape(&rt, "日")
	state := test_state(&rt)
	testing.expect(t, glyphs == 1 && notdef == 1 && requests == 1 && rt.text_engine.system_fallback_requests == 1,
		"a cluster nothing covers stays .notdef and is asked about once")
	testing.expect(t, alicorn.text_engine_registered_font_face_count(&rt.text_engine) == 0 &&
		state.candidates[1].probed && state.candidates[1].bytes.data == nil && state.candidates[2].bytes.data == nil,
		"a face that does not cover the text must not be retained")
	testing.expect(t, state.candidates[0].status == .Unavailable,
		"a missing face is recorded so it is not probed again")

	_, notdef, _ = test_shape(&rt, TEST_EMOJI_ONLY)
	testing.expect(t, notdef == 0, "a later cluster an earlier probe ruled in must still resolve")
}

@(test)
test_per_need_emoji_presentation_loads_the_color_face :: proc(t: ^testing.T) {
	if !test_fonts_present() { return }
	rt := alicorn.new_runtime(alicorn.Rect{0, 0, 320, 120})
	defer alicorn.destroy_runtime(&rt)
	if !testing.expect(t, test_arm(&rt, test_candidates()), "per-need resolution should arm") { return }
	// The bundled face covers U+00A9, so only its emoji presentation needs more.
	_, _, _ = test_shape(&rt, "©")
	testing.expect(t, alicorn.text_engine_registered_font_face_count(&rt.text_engine) == 0,
		"text presentation must stay on the bundled face")
	run, ok := alicorn.text_run_build(&rt.text_engine, "©️", 20, allocator=context.allocator)
	if !testing.expect(t, ok && len(run.glyphs) > 0, "the emoji-presentation run should build") { return }
	defer alicorn.text_run_destroy(&run)
	testing.expect(t, run.glyphs[0].font_source == .Fallback && run.glyphs[0].glyph_id != 0 &&
		test_state(&rt).candidates[1].status == .Loaded,
		"emoji presentation must load and use the color face even though another face covers the codepoint")
}

test_field_render :: proc(rt: ^alicorn.Runtime, value: string, field_value := "") -> (field, label: alicorn.Node_ID) {
	alicorn.invalidate_root(rt, "per-need text field test")
	ui, build := alicorn.begin_frame(rt)
	if !build { return }
	alicorn.container_begin(&ui, .Root, key=alicorn.key_string("fallback-root"), style=alicorn.layout_style(.Column, grow=1))
	label = alicorn.text(&ui, value, key=alicorn.key_string("fallback-label"))
	field = alicorn.text_field(&ui, field_value, key=alicorn.key_string("fallback-field"), style=alicorn.layout_style(width=240, height=40))
	alicorn.container_end(&ui)
	alicorn.end_frame(&ui)
	return
}

@(test)
test_per_need_first_appearance_measures_like_a_preloaded_face :: proc(t: ^testing.T) {
	if !test_fonts_present() { return }
	value := "ab " + TEST_EMOJI_ONLY + TEST_EMOJI_ONLY

	preloaded := alicorn.new_runtime(alicorn.Rect{0, 0, 320, 120})
	defer alicorn.destroy_runtime(&preloaded)
	if !testing.expect(t, alicorn.text_engine_load_default_fonts(&preloaded), "bundled fonts") { return }
	emoji, err := os.read_entire_file_from_path(TEST_EMOJI_FONT, context.allocator)
	if !testing.expect(t, err == nil, "the emoji face should be readable") { return }
	defer delete(emoji)
	face := alicorn.font_face_load(&preloaded, alicorn.font_file_load_bytes(&preloaded, emoji), 0)
	testing.expect(t, alicorn.font_face_add_fallback(&preloaded, .UI, face), "preload the emoji face")

	rt := alicorn.new_runtime(alicorn.Rect{0, 0, 320, 120})
	defer alicorn.destroy_runtime(&rt)
	if !testing.expect(t, test_arm(&rt, test_candidates()), "per-need resolution should arm") { return }

	_, expected_label := test_field_render(&preloaded, value)
	_, label := test_field_render(&rt, value)
	expected, expected_found := preloaded.nodes[expected_label]
	node, found := rt.nodes[label]
	if !testing.expect(t, found && expected_found && node.text_run_valid && expected.text_run_valid, "both labels should shape") { return }
	testing.expect(t, node.bounds == expected.bounds && node.text_run.width == expected.text_run.width,
		"the first frame that needs a face must lay out exactly like one that already had it")
}

@(test)
test_per_need_resolves_ime_preedit_and_committed_field_text :: proc(t: ^testing.T) {
	if !test_fonts_present() { return }
	rt := alicorn.new_runtime(alicorn.Rect{0, 0, 320, 120})
	defer alicorn.destroy_runtime(&rt)
	if !testing.expect(t, test_arm(&rt, test_candidates()), "per-need resolution should arm") { return }
	field, _ := test_field_render(&rt, "plain")
	if !testing.expect(t, field != 0, "the field should be retained") { return }
	_ = alicorn.focus(&rt, field)
	testing.expect(t, alicorn.text_engine_registered_font_face_count(&rt.text_engine) == 0,
		"an empty field and a Latin label need no platform face")

	testing.expect(t, alicorn.process_text_editing(&rt, field, TEST_EMOJI_ONLY, 0, 0), "the field should accept a preedit")
	_, _ = test_field_render(&rt, "plain")
	node := rt.nodes[field]
	testing.expect(t, node.composition_run_valid && len(node.composition_run.glyphs) == 1 &&
		node.composition_run.glyphs[0].glyph_id != 0 && node.composition_run.width > 0,
		"IME preedit must shape and measure with the face it needed on its first frame")

	// The application owns the value, so it describes the field with the commit.
	change := alicorn.process_text_input(&rt, field, TEST_SERIF_ONLY)
	if len(change.text) > 0 { delete(change.text, rt.persistent_allocator) }
	_, _ = test_field_render(&rt, "plain", TEST_SERIF_ONLY)
	node = rt.nodes[field]
	testing.expect(t, node.text_run_valid && len(node.text_run.glyphs) == 1 && node.text_run.glyphs[0].glyph_id != 0,
		"committed field text must shape with its own face on its first frame")
}

@(test)
test_per_need_skips_a_face_it_cannot_parse :: proc(t: ^testing.T) {
	if !test_fonts_present() { return }
	rt := alicorn.new_runtime(alicorn.Rect{0, 0, 320, 120})
	defer alicorn.destroy_runtime(&rt)
	candidates := make([]Fallback_Candidate, 2, context.temp_allocator)
	// A readable file that is not a font.
	candidates[0] = Fallback_Candidate{rank=0, roles={.UI}, path=#file}
	candidates[1] = test_candidates()[1]
	if !testing.expect(t, test_arm(&rt, candidates), "per-need resolution should arm") { return }
	_, notdef, _ := test_shape(&rt, TEST_EMOJI_ONLY)
	testing.expect(t, notdef == 0 && test_state(&rt).candidates[0].status == .Unavailable,
		"an unusable face is passed over for the next one that covers the text")
}

@(test)
test_platform_stack_stays_unread_until_needed :: proc(t: ^testing.T) {
	rt := alicorn.new_runtime(alicorn.Rect{0, 0, 320, 120})
	defer alicorn.destroy_runtime(&rt)
	if !testing.expect(t, load_default_fonts(&rt), "canonical desktop font initialization should succeed") { return }
	_, notdef, _ := test_shape(&rt, "Hello, Alicorn")
	testing.expect(t, notdef == 0 && rt.text_engine.system_fallback_requests == 0 &&
		alicorn.text_engine_registered_font_face_count(&rt.text_engine) == 0 &&
		!rt.text_engine.fallback_font_loaded && !rt.text_engine.monospace_fallback_font_loaded,
		"startup and Latin text must read no platform font")
}

// Per need must cover everything the eager stack covers on this machine.
@(test)
test_platform_per_need_covers_what_eager_covers :: proc(t: ^testing.T) {
	samples := []string{
		"↑↓→←", "Ελληνικά", "Привет", "語", "日本語 かな", "简体中文", "繁體中文", "한국어", "سلام",
		"⋯", "🎉", "❤️", "👍🏽", "👩‍💻", "1️⃣", "🇯🇵", "שלום", "ไทย",
	}
	eager := alicorn.new_runtime(alicorn.Rect{0, 0, 320, 120})
	defer alicorn.destroy_runtime(&eager)
	if !testing.expect(t, load_default_fonts(&eager, .Eager), "eager initialization") { return }
	// One runtime sees the samples in order, the other in reverse.
	forward := alicorn.new_runtime(alicorn.Rect{0, 0, 320, 120})
	defer alicorn.destroy_runtime(&forward)
	backward := alicorn.new_runtime(alicorn.Rect{0, 0, 320, 120})
	defer alicorn.destroy_runtime(&backward)
	if !testing.expect(t, load_default_fonts(&forward) && load_default_fonts(&backward), "per-need initialization") { return }
	for i in 0..<len(samples) {
		_, _, _ = test_shape(&forward, samples[i])
		_, _, _ = test_shape(&backward, samples[len(samples)-1-i])
	}
	for sample in samples {
		_, eager_missing, _ := test_shape(&eager, sample)
		_, forward_missing, forward_width := test_shape(&forward, sample)
		_, backward_missing, backward_width := test_shape(&backward, sample)
		testing.expectf(t, forward_missing <= eager_missing && backward_missing <= eager_missing,
			"%s: per need left %d/%d .notdef glyphs, eager %d", sample, forward_missing, backward_missing, eager_missing)
		testing.expectf(t, forward_width == backward_width,
			"%s: width must not depend on which text loaded faces first (%v vs %v)", sample, forward_width, backward_width)
	}
}

// Twemoji covers U+3030, which sits in the Chinese, Japanese and Korean blocks.
TEST_CJK_BLOCK_GLYPH :: "\u3030"

@(test)
test_per_need_cjk_order_follows_the_users_languages :: proc(t: ^testing.T) {
	neutral := fallback_cjk_order({"en-US", "fr-FR", "kok-IN"})
	testing.expect(t, neutral == {.Japanese, .Simplified_Chinese, .Traditional_Chinese, .Korean},
		"a list without these languages keeps the default order")
	testing.expect(t, fallback_cjk_order({"ko-KR", "ja-JP"}) == {.Korean, .Japanese, .Simplified_Chinese, .Traditional_Chinese},
		"named languages come first, in the user's order")
	for tag in ([?]string{"zh-Hant-TW", "zh_TW.UTF-8", "zh-HK"}) {
		testing.expectf(t, fallback_cjk_order({"en-US", tag})[0] == .Traditional_Chinese, "%s reads Traditional Chinese", tag)
	}
	for tag in ([?]string{"zh-Hans-TW", "zh_CN.UTF-8", "zh"}) {
		testing.expectf(t, fallback_cjk_order({tag})[0] == .Simplified_Chinese, "%s reads Simplified Chinese", tag)
	}
}

@(test)
test_per_need_never_reads_a_face_outside_its_blocks :: proc(t: ^testing.T) {
	if !test_fonts_present() { return }
	rt := alicorn.new_runtime(alicorn.Rect{0, 0, 320, 120})
	defer alicorn.destroy_runtime(&rt)
	arabic := [?][2]rune{{0x0600, 0x06FF}}
	candidates := test_candidates()
	candidates[0].serves = arabic[:]
	if !testing.expect(t, test_arm(&rt, candidates), "per-need resolution should arm") { return }
	_, notdef, _ := test_shape(&rt, TEST_EMOJI_ONLY)
	testing.expect(t, notdef == 0 && !test_state(&rt).candidates[0].probed,
		"a face consulted only for Arabic must not be read for a symbol")
	_, notdef, _ = test_shape(&rt, TEST_SERIF_ONLY)
	testing.expect(t, notdef == 1 && !test_state(&rt).candidates[0].probed,
		"nor for Latin text it happens to cover")
}

@(test)
test_per_need_loads_the_preferred_cjk_face_ahead :: proc(t: ^testing.T) {
	if !test_fonts_present() { return }
	rt := alicorn.new_runtime(alicorn.Rect{0, 0, 320, 120})
	defer alicorn.destroy_runtime(&rt)
	candidates := test_candidates()
	candidates[0].leads_cjk = true
	if !testing.expect(t, test_arm(&rt, candidates), "per-need resolution should arm") { return }
	_, _, _ = test_shape(&rt, TEST_EMOJI_ONLY)
	testing.expect(t, test_state(&rt).candidates[0].status == .Unprobed,
		"text outside those blocks does not bring in the preferred face")

	other := alicorn.new_runtime(alicorn.Rect{0, 0, 320, 120})
	defer alicorn.destroy_runtime(&other)
	if !testing.expect(t, test_arm(&other, candidates), "per-need resolution should arm") { return }
	_, notdef, _ := test_shape(&other, TEST_CJK_BLOCK_GLYPH)
	testing.expect(t, notdef == 0 && test_state(&other).candidates[0].status == .Loaded &&
		len(test_stack_files(&other, .UI)) == 2,
		"the preferred face goes in ahead of the face that covers the cluster")
}

@(test)
test_per_need_rejects_a_bitmap_color_face :: proc(t: ^testing.T) {
	if !test_fonts_present() { return }
	// Twemoji with its COLR table renamed to sbix: outlines remain, but they are
	// no longer what the font means to draw.
	data, err := os.read_entire_file_from_path(TEST_EMOJI_FONT, context.allocator)
	if !testing.expect(t, err == nil, "the emoji face should be readable") { return }
	defer delete(data)
	tables := int(data[4]) << 8 | int(data[5])
	for i in 0..<tables {
		record := data[12+16*i:][:4]
		if string(record) == "COLR" { copy(record, "sbix") }
	}
	directory, dir_err := os.make_directory_temp("", "alicorn-fonts-*", context.temp_allocator)
	if !testing.expect(t, dir_err == nil, "temporary directory") { return }
	defer os.remove_all(directory)
	path := strings.concatenate({directory, "/bitmap.ttf"}, context.temp_allocator)
	if !testing.expect(t, os.write_entire_file(path, data) == nil, "write the modified face") { return }

	rt := alicorn.new_runtime(alicorn.Rect{0, 0, 320, 120})
	defer alicorn.destroy_runtime(&rt)
	candidates := make([]Fallback_Candidate, 1, context.temp_allocator)
	candidates[0] = Fallback_Candidate{rank=0, roles={.UI}, path=path}
	if !testing.expect(t, test_arm(&rt, candidates), "per-need resolution should arm") { return }
	_, notdef, _ := test_shape(&rt, TEST_EMOJI_ONLY)
	testing.expect(t, notdef == 1 && test_state(&rt).candidates[0].status == .Unavailable,
		"a bitmap color face must be passed over, not drawn from its placeholders")
}

test_find_serif :: proc(query: Fallback_Query, allocator: mem.Allocator) -> (string, int) {
	if len(query.codepoints) == 2 && query.codepoints[0] == 'ŋ' && query.codepoints[1] == 'n' {
		return strings.clone(TEST_SERIF_FONT, allocator), 0
	}
	return "", 0
}

@(test)
test_per_need_keeps_its_own_copy_of_a_query :: proc(t: ^testing.T) {
	if !test_fonts_present() { return }
	rt := alicorn.new_runtime(alicorn.Rect{0, 0, 320, 120})
	defer alicorn.destroy_runtime(&rt)
	codepoints := [2]rune{'ŋ', 'n'}
	candidates := make([]Fallback_Candidate, 1, context.temp_allocator)
	candidates[0] = Fallback_Candidate{rank=0, roles={.UI}, find=test_find_serif, query={codepoints=codepoints[:]}}
	if !testing.expect(t, test_arm(&rt, candidates), "per-need resolution should arm") { return }
	codepoints = {}
	_, notdef, _ := test_shape(&rt, TEST_SERIF_ONLY)
	testing.expect(t, notdef == 0, "the face must be looked up with the codepoints the candidate was listed with")
}

@(test)
test_per_need_stops_at_a_preferred_face_that_covers_the_cluster :: proc(t: ^testing.T) {
	if !test_fonts_present() { return }
	rt := alicorn.new_runtime(alicorn.Rect{0, 0, 320, 120})
	defer alicorn.destroy_runtime(&rt)
	arabic := [?][2]rune{{0x0600, 0x06FF}}
	candidates := make([]Fallback_Candidate, 2, context.temp_allocator)
	// The preferred face covers the cluster but is not consulted for it, as a
	// Japanese pan-CJK face is not consulted for Hangul.
	candidates[0] = Fallback_Candidate{rank=1, roles={.UI}, path=TEST_EMOJI_FONT, leads_cjk=true, serves=arabic[:]}
	candidates[1] = Fallback_Candidate{rank=2, roles={.UI}, path=TEST_EMOJI_FONT}
	if !testing.expect(t, test_arm(&rt, candidates), "per-need resolution should arm") { return }
	_, notdef, _ := test_shape(&rt, TEST_CJK_BLOCK_GLYPH)
	state := test_state(&rt)
	testing.expect(t, notdef == 0 && state.candidates[0].status == .Loaded &&
		state.candidates[1].status == .Unprobed && state.candidates[1].bytes.data == nil,
		"the later face is neither loaded nor held once an earlier one draws the cluster")
}

@(test)
test_per_need_serves_the_role_that_asked :: proc(t: ^testing.T) {
	if !test_fonts_present() { return }
	rt := alicorn.new_runtime(alicorn.Rect{0, 0, 320, 120})
	defer alicorn.destroy_runtime(&rt)
	candidates := make([]Fallback_Candidate, 2, context.temp_allocator)
	// A UI-only face loaded ahead covers the cluster a monospace run asked about.
	candidates[0] = Fallback_Candidate{rank=0, roles={.UI}, general=true, path=TEST_EMOJI_FONT}
	candidates[1] = Fallback_Candidate{rank=1, roles={.UI, .Monospace}, path=TEST_EMOJI_FONT}
	if !testing.expect(t, test_arm(&rt, candidates), "per-need resolution should arm") { return }
	run, ok := alicorn.text_run_build(&rt.text_engine, TEST_EMOJI_ONLY, 20, font_role=.Monospace, allocator=context.allocator)
	if !testing.expect(t, ok && len(run.glyphs) == 1, "the monospace run should build") { return }
	defer alicorn.text_run_destroy(&run)
	testing.expect(t, run.glyphs[0].glyph_id != 0,
		"a face that joins only another role's stack must not end the search")
}

// The faces macOS ships are fixed, so their coverage is asserted outright. Linux
// depends on what is installed and is asserted where Fontconfig finds a face.
@(test)
test_platform_resolves_east_asian_and_arabic_text :: proc(t: ^testing.T) {
	when ODIN_OS == .Darwin || ODIN_OS == .Linux {
		rt := alicorn.new_runtime(alicorn.Rect{0, 0, 640, 120})
		defer alicorn.destroy_runtime(&rt)
		if !testing.expect(t, load_default_fonts(&rt), "per-need initialization") { return }
		for sample in ([?]string{"日本語 かな", "简体中文", "繁體中文", "한국어", "مرحبا"}) {
			_, notdef, width := test_shape(&rt, sample)
			when ODIN_OS == .Darwin {
				testing.expectf(t, notdef == 0 && width > 0, "%s left %d .notdef glyphs", sample, notdef)
			} else {
				if notdef > 0 { log.infof("%s: no installed face covers it", sample) }
				testing.expectf(t, width > 0, "%s should still measure", sample)
			}
		}
		_, _, _ = test_shape(&rt, "Ελληνικά ←")
		when ODIN_OS == .Darwin {
			for sample in ([?]string{"日本語 かな", "简体中文", "한국어", "مرحبا"}) {
				run, ok := alicorn.text_run_build(&rt.text_engine, sample, 20, font_role=.Monospace, allocator=context.allocator)
				missing := 0
				if ok { for glyph in run.glyphs { if glyph.glyph_id == 0 { missing += 1 } } }
				testing.expectf(t, ok && missing == 0, "monospace %s left %d .notdef glyphs", sample, missing)
				if ok { alicorn.text_run_destroy(&run) }
			}
		}
		for &candidate in test_state(&rt).candidates {
			when ODIN_OS == .Darwin {
				testing.expectf(t, candidate.status != .Unavailable,
					"%s was rejected: every script together must fit the registry", candidate.path)
			} else {
				testing.expectf(t, !candidate.general || candidate.status != .Unavailable || ui_fallback_font_path() == "",
					"a general face was not found although Fontconfig has one")
			}
		}
	}
}

// Color emoji on macOS needs alicorn:emoji. Asking must not read the script faces.
@(test)
test_darwin_emoji_does_not_read_script_faces :: proc(t: ^testing.T) {
	when ODIN_OS == .Darwin {
		rt := alicorn.new_runtime(alicorn.Rect{0, 0, 320, 120})
		defer alicorn.destroy_runtime(&rt)
		if !testing.expect(t, load_default_fonts(&rt), "per-need initialization") { return }
		_, _, _ = test_shape(&rt, "🎉")
		for &candidate in test_state(&rt).candidates {
			testing.expectf(t, candidate.general || !candidate.probed, "%s was read for an emoji", candidate.path)
		}
	}
}

@(test)
test_darwin_arabic_joins_and_runs_right_to_left :: proc(t: ^testing.T) {
	when ODIN_OS == .Darwin {
		rt := alicorn.new_runtime(alicorn.Rect{0, 0, 320, 120})
		defer alicorn.destroy_runtime(&rt)
		if !testing.expect(t, load_default_fonts(&rt), "per-need initialization") { return }
		// seen, lam, alef, meem
		run, ok := alicorn.text_run_build(&rt.text_engine, "سلام", 20, allocator=context.allocator)
		if !testing.expect(t, ok && len(run.glyphs) > 0, "the Arabic run should build") { return }
		defer alicorn.text_run_destroy(&run)
		face, found := alicorn.text_engine_font_face(&rt.text_engine, run.glyphs[0].font_face)
		if !testing.expect(t, found, "Arabic text should use a registered face") { return }
		seen_alone := runa.font_lookup_glyph(&face.font, 'س')
		joined := true
		for glyph in run.glyphs { joined &&= glyph.glyph_id != seen_alone }
		testing.expect(t, len(run.glyphs) < 4 && joined,
			"letters must take their joined forms and lam-alef must ligate")
		testing.expect(t, run.glyphs[0].cluster_start > run.glyphs[len(run.glyphs)-1].cluster_start,
			"glyphs must be ordered right to left")
	}
}
