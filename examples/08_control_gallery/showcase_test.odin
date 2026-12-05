package main

// Behavioral checks for the showcase's custom controls: the rotary knob, the
// scrubbable playhead, the XY pad, live treatment replacement, and settled work.

import "core:fmt"
import "core:math"
import "core:testing"
import "core:time"
import alicorn "alicorn:runtime"
import testui "alicorn:testui"
import ui "alicorn:ui"

@(test)
test_gallery_wide_waveform_geometry_fits_surface_budget :: proc(t: ^testing.T) {
	wide_count := gallery_signal_trace_point_count(2300, 1)
	stroke_vertices := alicorn.GPU_Surface_Stroke_Path_Vertex_Count(wide_count)
	fill_vertices := SIGNAL_FILL_BIN_COUNT*alicorn.GPU_SURFACE_RECTANGLE_VERTICES
	grid_vertices := SIGNAL_GRID_SEGMENT_COUNT*alicorn.GPU_SURFACE_RECTANGLE_VERTICES
	total_vertices := stroke_vertices+fill_vertices+grid_vertices
	testing.expectf(t, wide_count == SIGNAL_MAX_TRACE_POINTS && total_vertices+SIGNAL_RESERVED_GEOMETRY_VERTICES <= alicorn.GPU_SURFACE_MAX_VERTICES,
		"wide waveform should fit Alicorn's retained surface mesh budget with headroom: %d points, %d stroke + %d fill + %d grid + %d reserved = %d/%d vertices",
		wide_count, stroke_vertices, fill_vertices, grid_vertices, SIGNAL_RESERVED_GEOMETRY_VERTICES, total_vertices+SIGNAL_RESERVED_GEOMETRY_VERTICES, alicorn.GPU_SURFACE_MAX_VERTICES)
}

gallery_showcase_open :: proc(t: ^testing.T, app: ^App, section: Section, width := 1180, height := 756) -> (handle: testui.Test_Handle(App), ok: bool) {
	status: testui.Status
	handle, status = testui.open(app, render, width=width, height=height,
		initialize=gallery_interaction_test_initialize, render_overlays=gallery_render_overlays)
	ok = testing.expect(t, status == .Ok, fmt.tprintf("TestUI should render %v", section))
	return
}

gallery_showcase_element :: proc(t: ^testing.T, handle: ^testui.Test_Handle(App), role: alicorn.Semantic_Role, name: string) -> (node: alicorn.Node_ID, bounds: alicorn.Rect, ok: bool) {
	found := testui.find(handle, testui.Query{role=role, name=name, match_role=true, match_name=true})
	defer testui.destroy_find_result(&found)
	if !testing.expect(t, found.match == .Unique && found.element.has_bounds,
		fmt.tprintf("expected one %v named %q, got %v", role, name, found.match)) { return }
	return found.element.visual_node, found.element.bounds, true
}

gallery_pointer :: proc(handle: ^testui.Test_Handle(App), kind: alicorn.Pointer_Kind, x, y: f32) -> testui.Status {
	return testui.step(handle, testui.Input{kind=.Pointer, pointer=alicorn.Pointer_Event{
		kind=kind, x=x, y=y, button=alicorn.POINTER_BUTTON_PRIMARY,
	}})
}

gallery_static_text_semantic_matches :: proc(rt: ^alicorn.Runtime, visual_node: alicorn.Node_ID, value: string) -> bool {
	snapshot := alicorn.semantic_snapshot(rt)
	defer alicorn.semantic_snapshot_destroy(&snapshot)
	for semantic in snapshot.nodes {
		if semantic.visual_node == visual_node && semantic.role == .Static_Text && semantic.value == value { return true }
	}
	return false
}

gallery_font_shape_cache_entries :: proc(rt: ^alicorn.Runtime, family_id: alicorn.Font_Family_ID) -> int {
	family, family_found := alicorn.text_engine_font_family(&rt.text_engine, family_id)
	if !family_found || family == nil { return 0 }
	regular, regular_found := alicorn.text_engine_font_face(&rt.text_engine, family.regular)
	italic, italic_found := alicorn.text_engine_font_face(&rt.text_engine, family.italic)
	if !regular_found || !italic_found { return 0 }
	regular_ptr, italic_ptr := rawptr(&regular.font), rawptr(&italic.font)
	count := 0
	for key, _ in rt.text_engine.cache.index {
		if key.font_ptr == regular_ptr || key.font_ptr == italic_ptr { count += 1 }
	}
	return count
}

@(test)
test_gallery_knob_keyboard_capture_and_cancel :: proc(t: ^testing.T) {
	app, app_ok := gallery_interaction_test_app(.Workbench)
	if !testing.expect(t, app_ok) { return }
	defer ui.text_buffer_destroy(&app.name)
	handle, ok := gallery_showcase_open(t, &app, .Workbench)
	if !ok { return }
	defer testui.close(&handle)
	defer gallery_stop(&app)

	knob, bounds, found := gallery_showcase_element(t, &handle, .Slider, "Gain")
	if !found { return }
	if !testing.expect(t, alicorn.focus(handle.runtime, knob), "the Gain knob should accept keyboard focus") { return }
	_ = testui.step(&handle, testui.Input{kind=.Key, key=.Right})
	testing.expectf(t, abs(app.gain-0.76) < 0.001, "Right should add one step, got %.3f", app.gain)
	_ = testui.step(&handle, testui.Input{kind=.Key, key=.End})
	testing.expect(t, app.gain == 1, "End should jump to the maximum")
	_ = testui.step(&handle, testui.Input{kind=.Key, key=.Home})
	testing.expect(t, app.gain == 0, "Home should jump to the minimum")

	// Drag upward well outside the knob: capture keeps the gesture.
	cx, cy := bounds.x+bounds.w*0.5, bounds.y+bounds.h*0.5
	_ = gallery_pointer(&handle, .Down, cx, cy)
	_ = gallery_pointer(&handle, .Move, cx+300, cy-KNOB_DRAG_RANGE*0.5)
	testing.expectf(t, abs(app.gain-0.5) < 0.011, "a captured drag outside the knob should still adjust it, got %.3f", app.gain)
	_ = gallery_pointer(&handle, .Up, cx+300, cy-KNOB_DRAG_RANGE*0.5)
	testing.expect(t, app.knob_drag.active == 0 && alicorn.pointer_capture_owner(handle.runtime) == 0,
		"Up should end the knob's capture")
	gain_after_drag := app.gain

	// A host cancellation restores the value the gesture started from.
	_ = gallery_pointer(&handle, .Down, cx, cy)
	_ = gallery_pointer(&handle, .Move, cx, cy-KNOB_DRAG_RANGE*0.3)
	testing.expect(t, app.gain > gain_after_drag, "the second drag should move the knob")
	_ = gallery_pointer(&handle, .Cancel, cx, cy-KNOB_DRAG_RANGE*0.3)
	testing.expectf(t, app.gain == gain_after_drag && app.knob_drag.active == 0,
		"Cancel should restore %.3f, got %.3f", gain_after_drag, app.gain)
}

@(test)
test_gallery_playhead_scrub_and_keys :: proc(t: ^testing.T) {
	app, app_ok := gallery_interaction_test_app(.Workbench)
	if !testing.expect(t, app_ok) { return }
	defer ui.text_buffer_destroy(&app.name)
	handle, ok := gallery_showcase_open(t, &app, .Workbench)
	if !ok { return }
	defer testui.close(&handle)
	defer gallery_stop(&app)

	_, bounds, found := gallery_showcase_element(t, &handle, .Slider, "Playhead")
	if !found { return }
	y := bounds.y+bounds.h*0.5
	_ = gallery_pointer(&handle, .Down, bounds.x+bounds.w*0.25, y)
	testing.expectf(t, abs(app.playhead_ms-GALLERY_WINDOW_MS*0.25) < 0.05, "pressing the plot should place the playhead, got %.2f", app.playhead_ms)
	testing.expect(t, app.scrubbing && app.playing, "scrubbing should capture the pointer without stopping transport")
	_ = gallery_pointer(&handle, .Move, bounds.x+bounds.w+200, y+300)
	testing.expect(t, app.playhead_ms == GALLERY_WINDOW_MS, "a captured scrub past the plot should clamp to its end")
	_ = gallery_pointer(&handle, .Up, bounds.x+bounds.w+200, y+300)
	testing.expect(t, !app.scrubbing, "Up should end the scrub")
	_ = testui.step(&handle, testui.Input{kind=.Key, key=.Home})
	testing.expect(t, app.playhead_ms == 0, "Home should move the focused playhead to the start")
}

@(test)
test_gallery_xy_pad_capture :: proc(t: ^testing.T) {
	app, app_ok := gallery_interaction_test_app(.Surfaces)
	if !testing.expect(t, app_ok) { return }
	defer ui.text_buffer_destroy(&app.name)
	handle, ok := gallery_showcase_open(t, &app, .Surfaces)
	if !ok { return }
	defer testui.close(&handle)
	defer gallery_stop(&app)

	_, bounds, found := gallery_showcase_element(t, &handle, .Group, "Filter pad")
	if !found { return }
	_ = gallery_pointer(&handle, .Down, bounds.x+bounds.w*0.25, bounds.y+bounds.h*0.75)
	testing.expectf(t, abs(app.pad_x-0.25) < 0.01 && abs(app.pad_y-0.75) < 0.01,
		"pressing the pad should place the puck, got %.2f, %.2f", app.pad_x, app.pad_y)
	_ = gallery_pointer(&handle, .Move, bounds.x-400, bounds.y-400)
	testing.expect(t, app.pad_x == 0 && app.pad_y == 0, "a captured drag outside the pad should clamp to its corner")
	_ = gallery_pointer(&handle, .Cancel, bounds.x-400, bounds.y-400)
	testing.expect(t, !app.pad_dragging && app.pad_cancelled == 1, "Cancel should end the pad gesture once")
	_ = testui.step(&handle, testui.Input{kind=.Key, key=.Home})
	testing.expect(t, app.pad_x == 0.5 && app.pad_y == 0.5, "Home should recenter the focused pad")
}

@(test)
test_gallery_theme_bound_display_families_preserve_identity_focus_and_semantics :: proc(t: ^testing.T) {
	app, app_ok := gallery_interaction_test_app(.Motion)
	if !testing.expect(t, app_ok) { return }
	defer ui.text_buffer_destroy(&app.name)
	handle, ok := gallery_showcase_open(t, &app, .Motion)
	if !ok { return }
	defer testui.close(&handle)
	defer gallery_stop(&app)

	display_id, display_found := alicorn.node_by_key(handle.runtime, alicorn.key_string("gallery-typography-display"), .Text)
	caption_id, caption_found := alicorn.node_by_key(handle.runtime, alicorn.key_string("gallery-typography-caption"), .Text)
	if !testing.expect(t, display_found && caption_found, "the display specimen should expose both text nodes semantically") { return }
	if !testing.expect(t, gallery_static_text_semantic_matches(handle.runtime, display_id, "A considered sound") &&
		gallery_static_text_semantic_matches(handle.runtime, caption_id, "Every detail has room to breathe."),
		"both typography specimens should be exported as static text") { return }
	picker_id, picker_found := alicorn.node_by_key(handle.runtime, alicorn.key_string("gallery-treatment"), .Button)
	if !testing.expect(t, picker_found && alicorn.focus(handle.runtime, picker_id),
		"the treatment picker should accept focus before a live font-family switch") { return }

	initial_gain := app.gain
	seen_faces: [Treatment]alicorn.Font_Face_ID
	switch_samples: [51]i64
	newsreader_family_id := app.display_families[.Paper]
	newsreader_shape_entries_before := gallery_font_shape_cache_entries(handle.runtime, newsreader_family_id)
	newsreader_shape_entries_after_first_use := 0
	newsreader_shape_entries_after_reuse := 0
	newsreader_rasterizations_before := u64(0)
	newsreader_rasterizations_after := u64(0)
	newsreader_atlas_alpha_bytes := 0
	newsreader_atlas_color_bytes := 0
	choices := [3]Theme_Choice{.Paper, .Hardware, .Ember}
	for index in 0..<len(switch_samples) {
		choice := choices[index%len(choices)]
		treatment := Treatment(choice)
		display := handle.runtime.nodes[display_id]
		generation_before := display.text_run_generation
		started := time.now()
		app.theme_choice = choice
		alicorn.invalidate_root(handle.runtime, "gallery typography family switch test")
		status := testui.advance_time(&handle, 16_000_000)
		switch_samples[index] = i64(time.duration_nanoseconds(time.since(started)))
		if !testing.expect(t, status == .Ok, "the Gallery should describe after a typography theme switch") { return }

		display_after, display_still := handle.runtime.nodes[display_id]
		caption_after, caption_still := handle.runtime.nodes[caption_id]
		theme_id := app.treatment_themes[treatment]
		family_id := alicorn.style_theme_font_family(handle.runtime, theme_id, .Display)
		if !testing.expect(t, display_still && caption_still && display_after.text_run_valid && caption_after.text_run_valid,
			"theme replacement should reshape both retained Display-role runs") { return }
		if !testing.expect(t, display_after.id == display_id && caption_after.id == caption_id &&
			alicorn.focused_node(handle.runtime) == picker_id && app.gain == initial_gain,
			"changing the Display family should preserve text identity, picker focus, and application-owned values") { return }
		if !testing.expect(t, display_after.style_environment.theme == theme_id &&
			(family_id != 0) == (choice != .Ember),
			"Paper and Hardware should bind a family while Ember inherits the built-in Display face") { return }
		seen_faces[treatment] = display_after.text_run.glyphs[0].font_face
		if choice == .Paper && newsreader_shape_entries_after_first_use == 0 {
			newsreader_shape_entries_after_first_use = gallery_font_shape_cache_entries(handle.runtime, newsreader_family_id)
			newsreader_rasterizations_before = handle.runtime.text_engine.glyph_rasterizations
			// TestUI deliberately does not rasterize glyphs. Explicitly rasterize
			// this specimen to measure CPU atlas allocation without claiming a GPU
			// upload or presentation measurement.
			for glyph in display_after.text_run.glyphs {
				_, _, glyph_ok := alicorn.text_engine_glyph(&handle.runtime.text_engine,
					glyph.glyph_id, display_after.text_run.size,
					font_weight=glyph.font_weight, face_id=glyph.font_face)
				if !testing.expect(t, glyph_ok, "Newsreader display glyphs should rasterize into the CPU atlas") { return }
			}
			for glyph in caption_after.text_run.glyphs {
				_, _, glyph_ok := alicorn.text_engine_glyph(&handle.runtime.text_engine,
					glyph.glyph_id, caption_after.text_run.size,
					font_weight=glyph.font_weight, face_id=glyph.font_face)
				if !testing.expect(t, glyph_ok, "Newsreader italic caption glyphs should rasterize into the CPU atlas") { return }
			}
			newsreader_rasterizations_after = handle.runtime.text_engine.glyph_rasterizations
			for page in handle.runtime.text_engine.atlas.pages_alpha {
				newsreader_atlas_alpha_bytes += len(page.pixels)
			}
			for page in handle.runtime.text_engine.atlas.pages_color {
				newsreader_atlas_color_bytes += len(page.pixels)
			}
		}
		if choice == .Paper || choice == .Hardware {
			if !testing.expect(t, caption_after.text_run.glyphs[0].font_face != display_after.text_run.glyphs[0].font_face,
				"Paper and Hardware captions should resolve to their distinct authentic italic face") { return }
		} else if !testing.expect(t, caption_after.text_run.glyphs[0].font_face == display_after.text_run.glyphs[0].font_face,
			"Ember should retain its upright sans-serif face") { return }

		if !testing.expect(t,
			gallery_static_text_semantic_matches(handle.runtime, display_id, "A considered sound") &&
			gallery_static_text_semantic_matches(handle.runtime, caption_id, "Every detail has room to breathe."),
			"assistive text semantics should remain stable across live family remapping") { return }
		if !testing.expect(t, display_after.text_run_generation > generation_before,
			"the active Display family change should rebuild its shaped product without replacing the node") { return }
		if choice == .Paper && index >= 3 {
			newsreader_shape_entries_after_reuse = gallery_font_shape_cache_entries(handle.runtime, newsreader_family_id)
		}
	}
	if !testing.expect(t, seen_faces[.Paper] != seen_faces[.Hardware] && seen_faces[.Paper] != seen_faces[.Ember] &&
		seen_faces[.Hardware] != seen_faces[.Ember],
		"Paper, Hardware, and Ember should resolve Display to three distinct font faces") { return }
	if !testing.expect(t, app.newsreader_source_bytes == len(GALLERY_NEWSREADER_REGULAR)+len(GALLERY_NEWSREADER_ITALIC) &&
		app.newsreader_registered_faces == 2 && app.newsreader_retained_bytes >= i64(app.newsreader_source_bytes),
		"the Gallery should report the exact optional font payload and Runtime-owned registration allocation") { return }
	if !testing.expect(t, newsreader_shape_entries_after_first_use > newsreader_shape_entries_before &&
		newsreader_shape_entries_after_reuse == newsreader_shape_entries_after_first_use,
		"reusing the already shaped Newsreader specimen should not grow the shaping cache") { return }
	if !testing.expect(t, newsreader_rasterizations_after > newsreader_rasterizations_before &&
		newsreader_atlas_alpha_bytes > 0 && newsreader_atlas_color_bytes == 0,
		"the monochrome Newsreader sample should allocate alpha atlas pages without color pages") { return }

	for i := 1; i < len(switch_samples); i += 1 {
		value := switch_samples[i]
		j := i-1
		for j >= 0 && switch_samples[j] > value {
			switch_samples[j+1] = switch_samples[j]
			j -= 1
		}
		switch_samples[j+1] = value
	}
	p95_index := (len(switch_samples)*95+99)/100-1
	fmt.printf("GALLERY_TYPOGRAPHY_SWITCH testui_wall_samples=%d median_ns=%d p95_ns=%d newsreader_source_bytes=%d registration_live_bytes=%d registration_nonfile_bytes=%d registered_faces=%d shaping_cache_before=%d after_first=%d after_reuse=%d rasterizations=%d alpha_atlas_bytes=%d color_atlas_bytes=%d\n",
		len(switch_samples), switch_samples[len(switch_samples)/2], switch_samples[p95_index],
		app.newsreader_source_bytes, app.newsreader_retained_bytes,
		app.newsreader_retained_bytes-i64(app.newsreader_source_bytes), app.newsreader_registered_faces,
		newsreader_shape_entries_before, newsreader_shape_entries_after_first_use,
		newsreader_shape_entries_after_reuse,
		newsreader_rasterizations_after-newsreader_rasterizations_before,
		newsreader_atlas_alpha_bytes, newsreader_atlas_color_bytes)
}

@(test)
test_gallery_treatment_switch_keeps_identity_and_settles :: proc(t: ^testing.T) {
	app, app_ok := gallery_interaction_test_app(.Workbench)
	if !testing.expect(t, app_ok) { return }
	defer ui.text_buffer_destroy(&app.name)
	handle, ok := gallery_showcase_open(t, &app, .Workbench)
	if !ok { return }
	defer testui.close(&handle)
	defer gallery_stop(&app)

	knob, before, found := gallery_showcase_element(t, &handle, .Slider, "Frequency")
	if !found { return }
	_ = alicorn.focus(handle.runtime, knob)
	for choice in ([3]Theme_Choice{.Hardware, .Paper, .Ember}) {
		app.theme_choice = choice
		alicorn.invalidate_root(handle.runtime, "test treatment switch")
		_ = testui.advance_time(&handle, 16_000_000)
		same, after, still := gallery_showcase_element(t, &handle, .Slider, "Frequency")
		if !still { return }
		spec := gallery_spec(&app)
		testing.expectf(t, same == knob && alicorn.focused_node(handle.runtime) == knob,
			"%v should keep the knob's identity and focus", choice)
		testing.expectf(t, after.w == gallery_band(&app, true).knob, "%v should apply its hero knob size %.0f, got %.0f", choice, gallery_band(&app, true).knob, after.w)
	}
	_ = before

	// Let motion settle, then a further second of idle time must do no work.
	_ = testui.advance_time(&handle, 3_000_000_000)
	_ = testui.advance_time(&handle, 1_000_000_000)
	work := testui.last_turn(&handle).work
	testing.expectf(t, work.descriptions_emitted == 0 && work.layout_nodes_visited == 0 && work.paint_nodes_visited == 0,
		"a settled Workbench should do no work, got describe %d layout %d paint %d",
		work.descriptions_emitted, work.layout_nodes_visited, work.paint_nodes_visited)
}

@(test)
test_gallery_treatment_card_use_switches_the_app :: proc(t: ^testing.T) {
	app, app_ok := gallery_interaction_test_app(.Motion)
	if !testing.expect(t, app_ok) { return }
	defer ui.text_buffer_destroy(&app.name)
	handle, ok := gallery_showcase_open(t, &app, .Motion)
	if !ok { return }
	defer testui.close(&handle)
	defer gallery_stop(&app)

	// Cards are ordered Ember, Paper, Hardware from left to right.
	paper, _, paper_found := gallery_showcase_card_use(t, &handle, 1)
	if !testing.expect(t, paper_found, "the Paper card should expose its Use button") { return }

	// Turn the Paper card's Gain knob first: a click right after a captured
	// drag must still reach the Use button.
	knobs: [3]alicorn.Rect
	knob_count := 0
	snapshot := testui.find(&handle, testui.Query{role=.Slider, name="Gain", match_role=true, match_name=true})
	testui.destroy_find_result(&snapshot)
	for id, node_value in handle.runtime.nodes {
		if node_value == nil || !node_value.active || node_value.kind != .Button || knob_count >= 3 { continue }
		key, key_ok := alicorn.node_identity_key(handle.runtime, id)
		if !key_ok || key != alicorn.key_string("knob") { continue }
		info, _ := alicorn.node_info(handle.runtime, id)
		if info.bounds.y > paper.y { continue }
		if info.bounds.x > paper.x-40 && info.bounds.x < paper.x+40 {
			knobs[knob_count] = info.bounds
			knob_count += 1
		}
	}
	if testing.expect(t, knob_count >= 1, "the Paper card should have a Gain knob above its Use button") {
		k := knobs[0]
		gain_before := app.gain
		_ = gallery_pointer(&handle, .Down, k.x+k.w*0.5, k.y+k.h*0.5)
		_ = gallery_pointer(&handle, .Move, k.x+k.w*0.5, k.y+k.h*0.5+20)
		_ = gallery_pointer(&handle, .Move, k.x+k.w*0.5, k.y+k.h*0.5+40)
		_ = gallery_pointer(&handle, .Up, k.x+k.w*0.5, k.y+k.h*0.5+40)
		testing.expect(t, app.gain < gain_before, "the Paper card's knob should share the Workbench gain")
		paper, _, paper_found = gallery_showcase_card_use(t, &handle, 1)
	}
	_ = testui.click_at(&handle, paper.x+paper.w*0.5, paper.y+paper.h*0.5)
	testing.expectf(t, app.theme_choice == .Paper, "Use on the Paper card should switch the app, got %v", app.theme_choice)
}

// gallery_showcase_card_use returns the bounds of the nth card's Use button,
// counting from the left.
gallery_showcase_card_use :: proc(t: ^testing.T, handle: ^testui.Test_Handle(App), nth: int) -> (bounds: alicorn.Rect, node: alicorn.Node_ID, ok: bool) {
	found: [3]alicorn.Node_ID
	xs: [3]f32
	count := 0
	for id, node_value in handle.runtime.nodes {
		if node_value == nil || !node_value.active || node_value.kind != .Button || count >= 3 { continue }
		key, key_ok := alicorn.node_identity_key(handle.runtime, id)
		if !key_ok || key != alicorn.key_string("use") { continue }
		info, info_ok := alicorn.node_info(handle.runtime, id)
		if !info_ok { continue }
		found[count], xs[count] = id, info.bounds.x
		count += 1
	}
	if count != 3 || nth < 0 || nth >= 3 { return }
	for i in 0..<3 {
		rank := 0
		for j in 0..<3 { if xs[j] < xs[i] { rank += 1 } }
		if rank == nth {
			info, _ := alicorn.node_info(handle.runtime, found[i])
			return info.bounds, found[i], true
		}
	}
	return
}

// Gallery_Knob_View is what one rotary control shows and publishes.
Gallery_Knob_View :: struct {
	owner: alicorn.Node_ID,
	bounds: alicorn.Rect,
	semantic_value: string,
	numeric_value: f64,
	caption: string,
	caption_lines: int,
	// Paper's hairline-dot indicator reveals its painted fraction through its
	// position; the other anatomies report -1.
	indicator_fraction: f32,
}

gallery_child_keyed :: proc(rt: ^alicorn.Runtime, parent: alicorn.Node_ID, key: string) -> alicorn.Node_ID {
	node, found := rt.nodes[parent]
	if !found || node == nil { return 0 }
	for child in node.children {
		child_key, key_ok := alicorn.node_identity_key(rt, child)
		if key_ok && ui_keys_equal_string(child_key, key) { return child }
	}
	return 0
}

ui_keys_equal_string :: proc(key: alicorn.UI_Key, text: string) -> bool {
	value, is_string := key.(string)
	return is_string && value == text
}

// gallery_knob_views returns every rotary control labeled name, left to right.
gallery_knob_views :: proc(handle: ^testui.Test_Handle(App), name: string, views: ^[dynamic]Gallery_Knob_View) {
	rt := handle.runtime
	snapshot := alicorn.semantic_snapshot(rt, context.temp_allocator)
	defer alicorn.semantic_snapshot_destroy(&snapshot)
	for semantic in snapshot.nodes {
		if semantic.role != .Slider || semantic.label != name || semantic.visual_node == 0 { continue }
		key, key_ok := alicorn.node_identity_key(rt, semantic.visual_node)
		if !key_ok || !ui_keys_equal_string(key, "knob") { continue }
		info, _ := alicorn.node_info(rt, semantic.visual_node)
		view := Gallery_Knob_View{
			owner=semantic.visual_node, bounds=info.bounds,
			semantic_value=fmt.tprint(semantic.value), numeric_value=semantic.numeric_value,
			indicator_fraction=-1,
		}
		if row := gallery_child_keyed(rt, info.parent, "value-row"); row != 0 {
			if text := gallery_child_keyed(rt, row, "value"); text != 0 {
				view.caption = fmt.tprint(rt.nodes[text].text)
				view.caption_lines = alicorn.text_node_line_count(rt, text)
			}
		}
		// Only the dot is a small child; the other pointers span the knob.
		if mark := gallery_child_keyed(rt, semantic.visual_node, "pointer"); mark != 0 {
			mark_info, _ := alicorn.node_info(rt, mark)
			if mark_info.bounds.w < info.bounds.w*0.5 {
				dx := mark_info.bounds.x+mark_info.bounds.w*0.5-(info.bounds.x+info.bounds.w*0.5)
				dy := mark_info.bounds.y+mark_info.bounds.h*0.5-(info.bounds.y+info.bounds.h*0.5)
				angle := math.atan2(dy, dx)
				for angle < KNOB_START_ANGLE-0.01 { angle += 2*math.PI }
				view.indicator_fraction = (angle-KNOB_START_ANGLE)/KNOB_SWEEP
			}
		}
		append(views, view)
	}
	for i in 1..<len(views) {
		for j := i; j > 0 && views[j].bounds.x < views[j-1].bounds.x; j -= 1 {
			views[j], views[j-1] = views[j-1], views[j]
		}
	}
}

gallery_expect_knobs_agree :: proc(t: ^testing.T, handle: ^testui.Test_Handle(App), value: f32, when_: string) {
	views := make([dynamic]Gallery_Knob_View, context.temp_allocator)
	gallery_knob_views(handle, "Gain", &views)
	if !testing.expectf(t, len(views) == 3, "%s: expected three Gain knobs, got %d", when_, len(views)) { return }
	expected := gallery_format_gain(value)
	saw_indicator := false
	for view, index in views {
		testing.expectf(t, view.semantic_value == expected, "%s: card %d publishes %q, expected %q", when_, index, view.semantic_value, expected)
		testing.expectf(t, abs(view.numeric_value-f64(value)) < 0.0001, "%s: card %d numeric value %.3f, expected %.3f", when_, index, view.numeric_value, value)
		testing.expectf(t, view.caption == expected, "%s: card %d caption %q, expected %q", when_, index, view.caption, expected)
		testing.expectf(t, view.caption_lines == 1, "%s: card %d caption %q should be one line, got %d", when_, index, view.caption, view.caption_lines)
		if view.indicator_fraction >= 0 {
			saw_indicator = true
			testing.expectf(t, abs(view.indicator_fraction-value) < 0.01, "%s: card %d indicator at %.3f, expected %.3f", when_, index, view.indicator_fraction, value)
		}
	}
	testing.expectf(t, saw_indicator, "%s: the Paper card's indicator should be measurable", when_)
}

@(test)
test_gallery_knob_views_agree_after_input_and_settle :: proc(t: ^testing.T) {
	app, app_ok := gallery_interaction_test_app(.Motion)
	if !testing.expect(t, app_ok) { return }
	defer ui.text_buffer_destroy(&app.name)
	handle, ok := gallery_showcase_open(t, &app, .Motion)
	if !ok { return }
	defer testui.close(&handle)
	defer gallery_stop(&app)

	views := make([dynamic]Gallery_Knob_View, context.temp_allocator)
	gallery_knob_views(&handle, "Gain", &views)
	if !testing.expectf(t, len(views) == 3, "the three treatment cards should each show a Gain knob, got %d", len(views)) { return }
	paper, hardware := views[1], views[2]

	// Keyboard input on the middle (Paper) card: the Ember card was described
	// before the change, so only a corrective pass can bring it into agreement.
	if !testing.expect(t, alicorn.focus(handle.runtime, paper.owner)) { return }
	_ = testui.step(&handle, testui.Input{kind=.Key, key=.Right})
	turn := testui.last_turn(&handle)
	testing.expectf(t, turn.descriptions <= 3, "a knob key should need at most one corrective description, got %d", turn.descriptions)
	gallery_expect_knobs_agree(t, &handle, app.gain, "after a key on the Paper card")

	// A captured drag on the last (Hardware) card.
	cx, cy := hardware.bounds.x+hardware.bounds.w*0.5, hardware.bounds.y+hardware.bounds.h*0.5
	_ = gallery_pointer(&handle, .Down, cx, cy)
	_ = gallery_pointer(&handle, .Move, cx, cy+KNOB_DRAG_RANGE*0.25)
	_ = gallery_pointer(&handle, .Up, cx, cy+KNOB_DRAG_RANGE*0.25)
	testing.expectf(t, abs(app.gain-0.51) < 0.011, "the Hardware drag should lower the shared gain, got %.3f", app.gain)
	gallery_expect_knobs_agree(t, &handle, app.gain, "after a drag on the Hardware card")

	// The correction is bounded: once settled, idle time does no work.
	_ = testui.advance_time(&handle, 3_000_000_000)
	_ = testui.advance_time(&handle, 1_000_000_000)
	work := testui.last_turn(&handle).work
	testing.expectf(t, work.descriptions_emitted == 0 && work.layout_nodes_visited == 0 && work.paint_nodes_visited == 0,
		"settled treatment cards should do no work, got describe %d layout %d paint %d",
		work.descriptions_emitted, work.layout_nodes_visited, work.paint_nodes_visited)
	testing.expect(t, !app.control_values_changed, "no corrective description should remain pending")
}

// Dragging a knob changes every card's value caption on each step, between
// narrower and wider strings. Each caption must stay on one line (a retained
// measurement once shaped a wider value at the previous value's width).
@(test)
test_gallery_knob_captions_stay_on_one_line_while_dragging :: proc(t: ^testing.T) {
	app, app_ok := gallery_interaction_test_app(.Motion)
	if !testing.expect(t, app_ok) { return }
	defer ui.text_buffer_destroy(&app.name)
	handle, ok := gallery_showcase_open(t, &app, .Motion)
	if !ok { return }
	defer testui.close(&handle)
	defer gallery_stop(&app)

	for name in ([3]string{"Pitch", "Mix", "Gain"}) {
		views := make([dynamic]Gallery_Knob_View, context.temp_allocator)
		gallery_knob_views(&handle, name, &views)
		if !testing.expectf(t, len(views) == 3, "expected three %s knobs, got %d", name, len(views)) { return }
		k := views[1].bounds
		cx, cy := k.x+k.w*0.5, k.y+k.h*0.5
		_ = gallery_pointer(&handle, .Down, cx, cy)
		for step in 0..=60 {
			// Up then back down: values widen and narrow repeatedly.
			travel := f32(step if step <= 30 else 60-step)*6
			_ = gallery_pointer(&handle, .Move, cx, cy-travel)
			clear(&views)
			gallery_knob_views(&handle, name, &views)
			for view, index in views {
				if view.caption_lines != 1 {
					testing.expectf(t, false, "%s card %d caption %q wrapped to %d lines at step %d",
						name, index, view.caption, view.caption_lines, step)
					_ = gallery_pointer(&handle, .Up, cx, cy)
					return
				}
			}
		}
		_ = gallery_pointer(&handle, .Up, cx, cy)
	}
}

// Assistive-technology value actions reach every treatment card's knob through
// its interaction scope (#271), and the shared-value agreement holds for them
// exactly as for keys and drags.
@(test)
test_gallery_knob_semantic_actions_keep_every_card_in_agreement :: proc(t: ^testing.T) {
	app, app_ok := gallery_interaction_test_app(.Motion)
	if !testing.expect(t, app_ok) { return }
	defer ui.text_buffer_destroy(&app.name)
	handle, ok := gallery_showcase_open(t, &app, .Motion)
	if !ok { return }
	defer testui.close(&handle)
	defer gallery_stop(&app)

	views := make([dynamic]Gallery_Knob_View, context.temp_allocator)
	gallery_knob_views(&handle, "Gain", &views)
	if !testing.expectf(t, len(views) == 3, "expected three Gain knobs, got %d", len(views)) { return }
	paper_id := alicorn.semantic_visual_id(views[1].owner)
	entity, found := handle.runtime.semantic_entities[paper_id]
	if !testing.expect(t, found, "the Paper card's knob should publish semantics") { return }
	testing.expectf(t, alicorn.semantic_actions_has(entity.node.actions, .Increment) &&
		alicorn.semantic_actions_has(entity.node.actions, .Decrement) &&
		alicorn.semantic_actions_has(entity.node.actions, .Set_Value),
		"the knob should advertise the value actions its scope accepts, got %v", entity.node.actions)

	start := app.gain
	testing.expect(t, testui.step(&handle, testui.Input{kind=.Semantic_Action, semantic_id=paper_id, semantic_action=.Increment}) == .Ok,
		"Increment should be accepted")
	testing.expectf(t, abs(app.gain-(start+0.01)) < 0.0001, "Increment should move one step, got %.3f", app.gain)
	gallery_expect_knobs_agree(t, &handle, app.gain, "after a semantic Increment on the Paper card")

	testing.expect(t, testui.step(&handle, testui.Input{kind=.Semantic_Action, semantic_id=paper_id, semantic_action=.Decrement}) == .Ok,
		"Decrement should be accepted")
	testing.expect(t, testui.step(&handle, testui.Input{kind=.Semantic_Action, semantic_id=paper_id, semantic_action=.Set_Value,
		semantic_numeric=0.3, semantic_has_numeric=true}) == .Ok, "a numeric Set_Value should be accepted")
	testing.expectf(t, abs(app.gain-0.3) < 0.0001, "Set_Value should apply, got %.3f", app.gain)
	gallery_expect_knobs_agree(t, &handle, app.gain, "after a semantic Set_Value on the Paper card")

	_ = testui.advance_time(&handle, 3_000_000_000)
	_ = testui.advance_time(&handle, 1_000_000_000)
	work := testui.last_turn(&handle).work
	testing.expectf(t, work.descriptions_emitted == 0 && work.layout_nodes_visited == 0 && work.paint_nodes_visited == 0,
		"settled cards should do no work after semantic input, got describe %d layout %d paint %d",
		work.descriptions_emitted, work.layout_nodes_visited, work.paint_nodes_visited)
}

// Panel heights come from stretch, not estimates: the Workbench band's two
// panels, and the three treatment cards, each share the tallest one's height.
@(test)
test_gallery_band_and_cards_share_heights_by_stretch :: proc(t: ^testing.T) {
	for section in ([2]Section{.Workbench, .Motion}) {
		for scale in ([2]f32{1, 1.5}) {
			app, app_ok := gallery_interaction_test_app(section)
			if !testing.expect(t, app_ok) { return }
			app.text_scale = scale
			handle, ok := gallery_showcase_open(t, &app, section)
			if !ok { ui.text_buffer_destroy(&app.name); return }
			label := fmt.tprintf("%v at %.1fx", section, scale)
			keys := [3]string{"signal-oscillator", "signal-output", ""} if section == .Workbench else [3]string{"card", "card", "card"}
			heights: [3]f32
			count := 0
			for id, node in handle.runtime.nodes {
				if node == nil || !node.active || count >= 3 { continue }
				key, key_ok := alicorn.node_identity_key(handle.runtime, id)
				if !key_ok { continue }
				text, is_text := key.(string)
				if !is_text { continue }
				matched := false
				for wanted in keys { if wanted != "" && text == wanted { matched = true } }
				if !matched { continue }
				info, _ := alicorn.node_info(handle.runtime, id)
				heights[count] = info.bounds.h
				count += 1
			}
			expected := 2 if section == .Workbench else 3
			if testing.expectf(t, count == expected, "%s: expected %d stretched panels, got %d", label, expected, count) {
				for index in 1..<count {
					testing.expectf(t, heights[index] == heights[0], "%s: panels should share one height, got %v", label, heights[:count])
				}
			}
			testui.close(&handle)
			gallery_stop(&app)
			ui.text_buffer_destroy(&app.name)
		}
	}
}
