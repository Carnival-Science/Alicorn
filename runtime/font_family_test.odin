#+build !js
package alicorn

import "core:testing"
import runa "../third_party/Runa"

FONT_FAMILY_TEST_UI :: #load("../assets/fonts/AtkinsonHyperlegibleNext-Variable.ttf")
FONT_FAMILY_TEST_UI_ITALIC :: #load("../assets/fonts/AtkinsonHyperlegibleNext-Italic-Variable.ttf")
FONT_FAMILY_TEST_MONO :: #load("../assets/fonts/AtkinsonHyperlegibleMono-Variable.ttf")
FONT_FAMILY_TEST_MONO_ITALIC :: #load("../assets/fonts/AtkinsonHyperlegibleMono-Italic-Variable.ttf")
FONT_FAMILY_TEST_EMOJI :: #load("../assets/fonts/emoji/Twemoji-17.0.3.ttf")

font_family_test_face :: proc(rt: ^Runtime, bytes: []u8) -> Font_Face_ID {
	file := font_file_load_bytes(rt, bytes)
	return font_face_load(rt, file, 0)
}

font_family_test_describe :: proc(rt: ^Runtime, theme_id: Style_Theme_ID) -> (ui_id, display_id: Node_ID) {
	if !rt.invalidated { invalidate_root(rt, "font family regression description") }
	ui, build := begin_frame(rt)
	if !build { return }
	container_begin(&ui, .Root, key=key_string("font-family-root"), style=layout_style(.Column, width=360, height=128, gap=4))
	scope := style_environment_push(&ui, Style_Environment{theme=theme_id})
	ui_id = text_simple(&ui, "Window", key=key_string("font-family-ui"), style=layout_style(width=300, height=32), font=.UI)
	display_id = text_simple(
		&ui, "Display", key=key_string("font-family-display"),
		style=layout_style(width=300, height=36), font=.Display,
		text_style=Text_Style{font_size=24, slant=.Italic},
	)
	style_environment_pop(&ui, scope)
	container_end(&ui)
	end_frame(&ui)
	return
}

font_family_test_describe_weighted_italic :: proc(rt: ^Runtime, theme_id: Style_Theme_ID, weight: f32) -> (display_id: Node_ID) {
	if !rt.invalidated { invalidate_root(rt, "font family weight regression description") }
	ui, build := begin_frame(rt)
	if !build { return }
	container_begin(&ui, .Root, key=key_string("font-family-weight-root"), style=layout_style(.Column, width=360, height=80))
	scope := style_environment_push(&ui, Style_Environment{theme=theme_id})
	display_id = text_simple(
		&ui, "Studio", key=key_string("font-family-weight-display"),
		style=layout_style(width=300, height=36), font=.Display,
		text_style=Text_Style{font_size=24, font_weight=weight, slant=.Italic},
	)
	style_environment_pop(&ui, scope)
	container_end(&ui)
	end_frame(&ui)
	return
}

font_family_test_settle :: proc(rt: ^Runtime) {
	for _ in 0..<5 {
		presentation, work := begin_presentation_frame(rt)
		if !work { break }
		end_presentation_frame(&presentation)
	}
}

@(test)
test_font_family_resolves_weight_per_slant_and_settles :: proc(t: ^testing.T) {
	rt := new_runtime(Rect{0,0,400,100})
	defer destroy_runtime(&rt)
	if !testing.expect(t, text_engine_load_default_fonts(&rt), "built-in UI and monospace faces should load") { return }
	static_regular := font_family_test_face(&rt, FONT_FAMILY_TEST_EMOJI)
	variable_italic := font_family_test_face(&rt, FONT_FAMILY_TEST_UI_ITALIC)
	static_face, static_found := text_engine_font_face(&rt.text_engine, static_regular)
	italic_face, italic_found := text_engine_font_face(&rt.text_engine, variable_italic)
	if !testing.expect(t, static_found && italic_found && static_face != nil && italic_face != nil &&
		!static_face.weight_axis.available && italic_face.weight_axis.available,
		"the fixture should pair a static regular face with a variable italic face") { return }
	family_id := font_family_register(&rt, Font_Family{regular=static_regular, italic=variable_italic})
	if !testing.expect(t, family_id != 0, "the static/variable faces should register as a family") { return }
	theme := DEFAULT_STYLE_THEME
	theme.font_families[.Display] = family_id
	theme_id := style_theme_register(&rt, theme)
	if !testing.expect(t, theme_id != 0, "the Display family should bind to a theme") { return }

	display_id := font_family_test_describe_weighted_italic(&rt, theme_id, 600)
	display, found := rt.nodes[display_id]
	if !testing.expect(t, found && display != nil && display.text_run_valid,
		"the italic Display text should produce a retained shaped run") { return }
	if !testing.expect(t, len(display.text_run.glyphs) > 0 && display.text_run.glyphs[0].font_face == variable_italic &&
		display.text_run.glyphs[0].font_weight == 600 && display.text_run.font_weight == 600,
		"the variable italic face should receive the requested semibold weight even when regular is static") { return }
	generation := display.text_run_generation
	shape_calls := rt.text_engine.shape_calls
	reused_id := font_family_test_describe_weighted_italic(&rt, theme_id, 600)
	_, retained := rt.nodes[reused_id]
	testing.expect(t, reused_id == display_id && retained && display.text_run_generation == generation &&
		rt.text_engine.shape_calls == shape_calls,
		"an unchanged clamped-weight description should reuse its settled shaped run")
}

@(test)
test_theme_bound_font_families_and_scoped_remapping :: proc(t: ^testing.T) {
	rt := new_runtime(Rect{0,0,400,160})
	defer destroy_runtime(&rt)
	testing.expect(t, text_engine_load_default_fonts(&rt), "built-in UI and monospace faces should load")

	regular := font_family_test_face(&rt, FONT_FAMILY_TEST_UI)
	italic := font_family_test_face(&rt, FONT_FAMILY_TEST_UI_ITALIC)
	oblique := font_family_test_face(&rt, FONT_FAMILY_TEST_MONO)
	mono_regular := font_family_test_face(&rt, FONT_FAMILY_TEST_MONO)
	mono_italic := font_family_test_face(&rt, FONT_FAMILY_TEST_MONO_ITALIC)
	emoji := font_family_test_face(&rt, FONT_FAMILY_TEST_EMOJI)
	first_fallbacks := [1]Font_Face_ID{emoji}
	first_family := font_family_register(&rt, Font_Family{
		regular=regular, italic=italic, oblique=oblique, fallbacks=first_fallbacks[:],
	})
	second_family := font_family_register(&rt, Font_Family{regular=mono_regular, italic=mono_italic})
	no_italic_family := font_family_register(&rt, Font_Family{regular=mono_regular})
	default_ui, default_ui_ok := text_run_build(&rt.text_engine, "Default", 20, font_role=.UI)
	default_display, default_display_ok := text_run_build(&rt.text_engine, "Default", 20, font_role=.Display)
	defer text_run_destroy(&default_ui)
	defer text_run_destroy(&default_display)
	testing.expect(t, regular != 0 && italic != 0 && oblique != 0 && emoji != 0 &&
		first_family != 0 && second_family != 0 && no_italic_family != 0,
		"registered faces should form immutable runtime-local families")
	testing.expect(t, default_ui_ok && default_display_ok && default_ui.width == default_display.width &&
		len(default_ui.glyphs) > 0 && len(default_display.glyphs) > 0 &&
		default_ui.glyphs[0].font_face == default_display.glyphs[0].font_face &&
		style_theme_font_family(&rt, DEFAULT_STYLE_THEME_ID, .Display) == 0,
		"an unbound Display role should preserve the built-in UI font behavior")
	if first_family == 0 || second_family == 0 || no_italic_family == 0 { return }
	late_display_fallback, late_display_fallback_ok := text_run_build(
		&rt.text_engine, "😀", 20, font_role=.Display, family_id=no_italic_family,
	)
	defer text_run_destroy(&late_display_fallback)
	if late_display_fallback_ok && late_display_fallback.font_generation&TEXT_RUN_FALLBACK_GENERATION_MASK != 0 {
		ui_fallback_added := font_face_add_fallback(&rt, .UI, emoji, prepend=true)
		refreshed_display_fallback, refreshed_display_fallback_ok := text_run_build(
			&rt.text_engine, "😀", 20, font_role=.Display, family_id=no_italic_family,
		)
		defer text_run_destroy(&refreshed_display_fallback)
		testing.expect(t, ui_fallback_added && refreshed_display_fallback_ok && len(refreshed_display_fallback.glyphs) > 0 &&
			refreshed_display_fallback.glyphs[0].font_face == emoji,
			"Display families should inherit a UI fallback added after an unresolved run")
		testing.expect(t, !text_run_font_generation_matches(&late_display_fallback, &rt.text_engine),
			"a newly preferred UI fallback should stale an unresolved Display run")
	} else {
		testing.expect(t, false, "the test Display family should initially leave emoji unresolved")
	}

	first_fallbacks[0] = regular
	family, family_found := text_engine_font_family(&rt.text_engine, first_family)
	testing.expect(t, family_found && len(family.fallbacks) == 1 && family.fallbacks[0] == emoji,
		"family registration should copy the ordered fallback IDs")

	first_theme := DEFAULT_STYLE_THEME
	first_theme.font_families[.Display] = first_family
	theme_id := style_theme_register(&rt, first_theme)
	testing.expect(t, theme_id != 0, "a theme should accept a family registered in its Runtime")
	if theme_id == 0 { return }
	ui_id, display_id := font_family_test_describe(&rt, theme_id)
	ui_node, ui_found := rt.nodes[ui_id]
	display_node, display_found := rt.nodes[display_id]
	testing.expect(t, ui_found && ui_node != nil, "the UI-role text node should be retained")
	testing.expect(t, display_found && display_node != nil, "the theme-bound Display text node should be retained")
	if !ui_found || !display_found || ui_node == nil || display_node == nil { return }
	testing.expect(t, display_node.font == .Display && display_node.style_environment.theme == theme_id &&
		style_theme_font_family(&rt, theme_id, .Display) == first_family,
		"the Display description should carry the active theme's family binding")
	stack := text_engine_font_stack(&rt.text_engine, .Display, family_id=first_family)
	testing.expect(t, len(stack) == 2 && stack[0] == &rt.text_engine.font_faces[regular].font,
		"a family stack should start with its registered regular face and include its fallback")
	normalized, source_map := text_normalize_controls("Display", context.temp_allocator)
	styled := text_style_spans_for_run(&rt.text_engine, normalized, source_map[:], len("Display"), nil,
		.Display, .Primary, first_family, .Italic, FONT_WEIGHT_REGULAR, context.temp_allocator)
	testing.expect(t, len(styled) == 1 && styled[0].start == 0 && styled[0].end == len("Display") &&
		styled[0].font == &rt.text_engine.font_faces[italic].font,
		"base italic style should produce one complete face span on UTF-8 boundaries")
	delete(styled)
	delete(source_map)
	style_span := [1]Text_Style_Span{{start=0, end=1, slant=.Italic, slant_set=true}}
	spanned_run, spanned_ok := text_run_build(
		&rt.text_engine, "AB", 20, font_role=.Display, family_id=first_family,
		text_style_spans=style_span[:],
	)
	defer text_run_destroy(&spanned_run)
	testing.expect(t, spanned_ok && len(spanned_run.glyphs) == 2 &&
		spanned_run.glyphs[0].font_face == italic && spanned_run.glyphs[1].font_face == regular,
		"a slant span should affect only its half-open grapheme range")
	upright_run, upright_ok := text_run_build(&rt.text_engine, "Display", 24, font_role=.Display, family_id=first_family)
	testing.expect(t, upright_ok, "a direct retained text build should accept the registered family")
	text_run_destroy(&upright_run)
	direct_run, direct_ok := text_run_build(&rt.text_engine, "Display", 24, font_role=.Display, family_id=first_family, slant=.Italic)
	testing.expect(t, direct_ok, "a direct retained text build should accept the registered italic face")
	text_run_destroy(&direct_run)
	if !display_node.text_run_valid { _ = prepare_text_run_node(&rt, display_node, 300) }
	testing.expect(t, ui_node.text_run_valid, "UI-role text should shape into a retained run")
	testing.expect(t, display_node.text_run_valid && len(display_node.text_run.glyphs) > 0,
		"theme-bound Display text should shape into a retained run")
	if !display_node.text_run_valid || len(display_node.text_run.glyphs) == 0 { return }
	ui_generation := ui_node.text_run_generation
	display_generation := display_node.text_run_generation
	testing.expect(t, display_node.text_run.glyphs[0].font_face == italic,
		"an authentic italic face should be selected for an italic Display request")

	italic_run, italic_ok := text_run_build(&rt.text_engine, "Ab", 20, font_role=.Display, family_id=first_family, slant=.Italic)
	defer text_run_destroy(&italic_run)
	oblique_run, oblique_ok := text_run_build(&rt.text_engine, "Ab", 20, font_role=.Display, family_id=first_family, slant=.Oblique)
	defer text_run_destroy(&oblique_run)
	upright_fallback, fallback_ok := text_run_build(&rt.text_engine, "Ab", 20, font_role=.Display, family_id=no_italic_family, slant=.Italic)
	defer text_run_destroy(&upright_fallback)
	emoji_run, emoji_ok := text_run_build(&rt.text_engine, "😀", 20, font_role=.Display, family_id=first_family)
	defer text_run_destroy(&emoji_run)
	emoji_italic_run, emoji_italic_ok := text_run_build(
		&rt.text_engine, "A😀", 20, font_role=.Display, family_id=first_family, slant=.Italic,
	)
	defer text_run_destroy(&emoji_italic_run)
	testing.expect(t, italic_ok && len(italic_run.glyphs) > 0 && italic_run.glyphs[0].font_face == italic,
		"italic should select its configured face")
	testing.expect(t, oblique_ok && len(oblique_run.glyphs) > 0 && oblique_run.glyphs[0].font_face == oblique,
		"oblique should select its configured face independently from italic")
	testing.expect(t, fallback_ok && len(upright_fallback.glyphs) > 0 && upright_fallback.glyphs[0].font_face == mono_regular,
		"a missing italic face should use the upright family face without synthetic slant")
	expected_missing_face_weight := text_engine_resolve_font_weight_for_font(
		&rt.text_engine, .Display, &rt.text_engine.font_faces[mono_regular].font, 900,
	)
	actual_missing_face_weight := text_engine_resolve_font_weight_for_slant(
		&rt.text_engine, .Display, .Primary, .Italic, no_italic_family, 900,
	)
	testing.expect(t, actual_missing_face_weight == expected_missing_face_weight,
		"a missing style face should resolve variable weight against its upright family face")
	testing.expect(t, emoji_ok && len(emoji_run.glyphs) == 1 && emoji_run.glyphs[0].font_face == emoji,
		"ordered family fallback should resolve a complete emoji grapheme on one face")
	testing.expect(t, emoji_italic_ok && len(emoji_italic_run.glyphs) == 2 &&
		emoji_italic_run.glyphs[0].font_face == italic && emoji_italic_run.glyphs[1].font_face == emoji,
		"an italic request should preserve an entire fallback emoji cluster while selecting the authentic Latin face")

	bad_theme := first_theme
	bad_theme.font_families[.Display] = Font_Family_ID(9999)
	testing.expect(t, style_theme_register(&rt, bad_theme) == 0,
		"theme registration should reject a family ID that is not registered in this Runtime")
	testing.expect(t, style_theme_replace(&rt, theme_id, bad_theme) == .Rejected &&
		style_theme_font_family(&rt, theme_id, .Display) == first_family,
		"an invalid family replacement should preserve the last good role binding")

	next_theme := first_theme
	next_theme.font_families[.Display] = second_family
	display_width := display_node.text_run.width
	old_typography_generation := display_node.style_generations.typography
	old_ui_generation := ui_node.style_generations.typography
	old_font_generation := rt.text_engine.font_generation
	testing.expect(t, style_theme_replace(&rt, theme_id, next_theme) == .Replaced,
		"a live theme should be able to remap its Display family")
	testing.expect(t, rt.text_engine.font_generation == old_font_generation &&
		display_node.style_generations.typography > old_typography_generation &&
		ui_node.style_generations.typography == old_ui_generation &&
		ui_node.text_run_generation == ui_generation,
		"theme remapping should invalidate only text using the changed role and must not reset global font caches")
	testing.expect(t, rt.invalidated,
		"a family remap must request a description so retained measurement can consume the new shaped font")
	retained_reuse_before := rt.stats.descriptions_retained_match
	remapped_ui_id, remapped_display_id := font_family_test_describe(&rt, theme_id)
	testing.expect(t, remapped_ui_id == ui_id && remapped_display_id == display_id,
		"the application description after a family remap should preserve retained node identities")
	testing.expect(t, rt.stats.descriptions_retained_match > retained_reuse_before,
		"the unchanged application description should take the retained subtree reuse path")
	testing.expect(t, display_node.text_run_valid && display_node.text_run.style_hash == text_run_style_hash(nil, second_family, .Italic),
		"the Display run should retain the new immutable family identity in its style key")
	testing.expect(t, display_node.text_run_valid && len(display_node.text_run.glyphs) > 0 && display_node.text_run.glyphs[0].font_face == mono_italic,
		"the remapped Display run should shape with its new authentic italic face")
	testing.expect(t, display_node.text_run_generation > display_generation && ui_node.text_run_generation == ui_generation,
		"theme remapping should reshape the changed role while leaving unrelated UI text retained")
	testing.expect(t, display_node.text_run.width != display_width,
		"the remapped family should update retained glyph measurements")
	testing.expect(t, display_node.id == display_id && ui_node.id == ui_id,
		"family remapping should preserve retained node identity")
}
