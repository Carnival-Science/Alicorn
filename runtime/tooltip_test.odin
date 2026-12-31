#+build !js
package alicorn

import "core:testing"

TOOLTIP_TEST_FONT :: #load("../assets/fonts/AtkinsonHyperlegibleNext-Variable.ttf")

tooltip_test_build :: proc(rt: ^Runtime) -> (source, neighbor: Node_ID) {
	ui, should_build := begin_frame(rt)
	if !should_build { return }
	container_begin_simple(&ui, .Root, label="tooltip-test-root", key=key_string("root"), style=layout_style(.Column, gap=0))
	source, _ = button_ex(&ui, "Match case", key="tooltip-source", style=layout_style(width=120, height=32))
	_ = tooltip(&ui, "Match case", delay_ms=500)
	neighbor, _ = button_ex(&ui, "Neighbor", key="tooltip-neighbor", style=layout_style(width=120, height=32))
	container_end(&ui)
	end_frame(&ui)
	return
}

@(test)
test_tooltip_hover_delay_presentation_and_true_idle :: proc(t: ^testing.T) {
	rt := new_runtime(Rect{0, 0, 220, 120})
	defer destroy_runtime(&rt)
	testing.expect(t, text_engine_load_font(&rt.text_engine, TOOLTIP_TEST_FONT), "tooltip should use Alicorn's loaded UI text role")
	source, neighbor := tooltip_test_build(&rt)
	if source == 0 || neighbor == 0 { testing.expect(t, false, "tooltip test controls should be retained"); return }
	original_focus := rt.focused
	point := Rect{rt.nodes[source].bounds.x+10, rt.nodes[source].bounds.y+10, 0, 0}
	_ = process_pointer(&rt, Pointer_Event{kind=.Move, x=point.x, y=point.y, timestamp_ns=1_000_000})
	testing.expect(t, rt.tooltip.target == source && rt.tooltip.deadline_ns == 501_000_000,
		"hover should arm one delay from the host's monotonic timestamp")
	testing.expect(t, tooltip_next_deadline(&rt) == 501_000_000, "the native host should be able to wait until the one-shot deadline")
	testing.expect(t, !tooltip_advance(&rt, 500_999_999) && !rt.tooltip.visible,
		"the tooltip must remain hidden until its full delay elapses")
	passes := rt.stats.display_finalization_full_passes
	testing.expect(t, tooltip_advance(&rt, 501_000_000) && rt.tooltip.visible,
		"the tooltip should become visible when the timer expires")
	testing.expect(t, rt.focused == original_focus, "showing a tooltip must not take keyboard focus")
	testing.expect(t, tooltip_next_deadline(&rt) == 0, "a visible tooltip must leave no recurring deadline armed")

	ui, ready := begin_presentation_frame(&rt)
	testing.expect(t, ready, "showing a tooltip should request one retained presentation")
	if ready { end_presentation_frame(&ui) }
	testing.expect(t, rt.stats.display_finalization_full_passes == passes)
	_ = sparse_display_assert_matches_full(t, &rt, "tooltip appended")
	background_found := false
	background_bounds := Rect{}
	text_found := false
	for command in rt.display {
		if color, ok := paint_surface_color(command); ok && color.r == 0.075 && color.g == 0.09 { background_found = true; background_bounds = command.bounds; break }
	}
	for command in rt.display {
		if text_paint, ok := command.payload.(Text_Paint); ok {
			if run, found := paint_text_run_resolve(&rt, text_paint.run); found && run.value == "Match case" { text_found = true }
		}
	}
	testing.expect(t, background_found && text_found, "the top-level tooltip layer should retain a background and shaped label")
	if background_found {
		bounds := background_bounds
		testing.expect(t, bounds.x >= rt.viewport.x && bounds.y >= rt.viewport.y &&
			bounds.x+bounds.w <= rt.viewport.x+rt.viewport.w && bounds.y+bounds.h <= rt.viewport.y+rt.viewport.h,
			"tooltip bounds should remain clamped to the viewport")
		hit := hit_test(&rt, bounds.x+bounds.w/2, bounds.y+bounds.h/2)
		testing.expect(t, hit == neighbor, "tooltip presentation must be hit-test transparent so the underlying control remains reachable")
	}
	testing.expect(t, rt.focused == original_focus && !rt.invalidated && !presentation_needs_frame(&rt),
		"settling the shown tooltip must preserve focus and return presentation to idle")

	passes = rt.stats.display_finalization_full_passes
	tooltip_dismiss(&rt)
	ui, ready = begin_presentation_frame(&rt)
	testing.expect(t, ready, "dismissing a visible tooltip should request one retained repaint")
	if ready { end_presentation_frame(&ui) }
	testing.expect(t, rt.stats.display_finalization_full_passes == passes)
	_ = sparse_display_assert_matches_full(t, &rt, "tooltip dismissed")
	for command in rt.display { testing.expect(t, command.owner != Node_ID(0), "dismissed tooltip commands must be removed before releasing their shaped text") }
	testing.expect(t, rt.tooltip.target == 0 && tooltip_next_deadline(&rt) == 0 &&
		!rt.invalidated && !presentation_needs_frame(&rt),
		"after dismissal Alicorn should return to true idle with no timer or whole-tree invalidation")
}

@(test)
test_tooltip_anchor_flips_and_clamps_to_viewport :: proc(t: ^testing.T) {
	viewport := Rect{10, 20, 200, 100}
	anchor := Rect{185, 108, 15, 10}
	placed := tooltip_placement(viewport, anchor, 90, 55)
	testing.expect(t, placed.x == 110 && placed.y == 53,
		"a tooltip near the lower-right edge should flip above and clamp horizontally")
	oversized := tooltip_placement(viewport, Rect{0, 20, 0, 0}, 400, 300)
	testing.expect(t, oversized.x >= viewport.x && oversized.y >= viewport.y &&
		oversized.x+oversized.w <= viewport.x+viewport.w && oversized.y+oversized.h <= viewport.y+viewport.h,
		"even oversized tooltip dimensions should be bounded by the viewport")
}

@(test)
test_tooltip_is_dismissed_by_pointer_exit_and_focus_change :: proc(t: ^testing.T) {
	rt := new_runtime(Rect{0, 0, 220, 120})
	defer destroy_runtime(&rt)
	_ = text_engine_load_font(&rt.text_engine, TOOLTIP_TEST_FONT)
	source, neighbor := tooltip_test_build(&rt)
	if source == 0 || neighbor == 0 { testing.expect(t, false, "tooltip test controls should be retained"); return }
	source_bounds := rt.nodes[source].bounds
	_ = process_pointer(&rt, Pointer_Event{kind=.Move, x=source_bounds.x+10, y=source_bounds.y+10, timestamp_ns=10})
	_ = process_pointer(&rt, Pointer_Event{kind=.Move, x=rt.nodes[neighbor].bounds.x+10, y=rt.nodes[neighbor].bounds.y+10, timestamp_ns=20})
	testing.expect(t, rt.tooltip.target == 0 && tooltip_next_deadline(&rt) == 0,
		"leaving the annotated control should cancel its pending hover timer")
	_ = process_pointer(&rt, Pointer_Event{kind=.Move, x=source_bounds.x+10, y=source_bounds.y+10, timestamp_ns=30})
	testing.expect(t, rt.tooltip.target == source, "re-entering the control should arm a fresh timer")
	_ = focus(&rt, neighbor)
	testing.expect(t, rt.tooltip.target == 0 && tooltip_next_deadline(&rt) == 0,
		"keyboard focus movement should dismiss a pending tooltip")
}

@(test)
test_tooltip_zero_delay_with_synthetic_zero_timestamp_keeps_deadline_armed :: proc(t: ^testing.T) {
	rt := new_runtime(Rect{0, 0, 220, 120})
	defer destroy_runtime(&rt)
	source, _ := tooltip_test_build(&rt)
	if source == 0 { testing.expect(t, false, "tooltip source should be retained"); return }
	rt.nodes[source].tooltip_delay_ms = 0
	tooltip_pointer_update(&rt, source, 0)
	testing.expect(t, tooltip_next_deadline(&rt) == 1,
		"zero is reserved as the no-deadline sentinel, so zero-time immediate tooltips must remain armed")
}

Tooltip_Theme_Test_Scene :: struct {
	outer, inner:   Style_Theme_ID, // 0 pushes nothing
	accessibility: Accessibility_Appearance_Preferences,
}

// tooltip_theme_test_describe puts "outer" in one style scope and "inner" in a scope
// nested inside it. Each owns a tooltip.
tooltip_theme_test_describe :: proc(rt: ^Runtime, scene: Tooltip_Theme_Test_Scene) -> (outer, inner: Node_ID) {
	ui, should_build := begin_frame(rt)
	if !should_build { return }
	container_begin_simple(&ui, .Root, label="tooltip-theme-root", key=key_string("root"), style=layout_style(.Column, gap=0))
	outer_scope := style_environment_push(&ui, {theme=scene.outer, accessibility=scene.accessibility, accessibility_set=true})
	outer, _ = button_ex(&ui, "Outer", key="outer", style=layout_style(width=120, height=32))
	_ = tooltip(&ui, "Outer help", delay_ms=0)
	container_begin_simple(&ui, .Container, key=key_string("nested"), style=layout_style(.Column, width=120, height=32))
	inner_scope := style_environment_push(&ui, {theme=scene.inner})
	inner, _ = button_ex(&ui, "Inner", key="inner", style=layout_style(width=120, height=32))
	_ = tooltip(&ui, "Inner help", delay_ms=0)
	style_environment_pop(&ui, inner_scope)
	container_end(&ui)
	style_environment_pop(&ui, outer_scope)
	container_end(&ui)
	end_frame(&ui)
	return
}

tooltip_theme_test_theme :: proc(surface, border, text: Color) -> Style_Theme {
	theme := DEFAULT_STYLE_THEME
	theme.colors[int(Style_Color_Role.Surface)] = surface
	theme.colors[int(Style_Color_Role.Border)] = border
	theme.colors[int(Style_Color_Role.Text)] = text
	return theme
}

tooltip_theme_test_present :: proc(t: ^testing.T, rt: ^Runtime, loc := #caller_location) {
	ui, ready := begin_presentation_frame(rt)
	if testing.expect(t, ready, "a change to a visible tooltip should be presented", loc=loc) { end_presentation_frame(&ui) }
}

tooltip_theme_test_show :: proc(t: ^testing.T, rt: ^Runtime, owner: Node_ID, loc := #caller_location) {
	bounds := rt.nodes[owner].bounds
	_ = process_pointer(rt, Pointer_Event{kind=.Move, x=bounds.x+10, y=bounds.y+10, timestamp_ns=10})
	testing.expect(t, tooltip_advance(rt, 20) && rt.tooltip.target == owner, "the tooltip should be shown", loc=loc)
	tooltip_theme_test_present(t, rt, loc)
}

// tooltip_theme_test_colors reads what was painted: a background, four edges, a label.
tooltip_theme_test_colors :: proc(t: ^testing.T, rt: ^Runtime, loc := #caller_location) -> (background, border, text: Color) {
	surfaces := 0
	for command in rt.display {
		if command.owner != 0 { continue }
		if color, ok := paint_surface_color(command); ok {
			if surfaces == 0 { background = color } else { border = color }
			surfaces += 1
		} else if paint, is_text := command.payload.(Text_Paint); is_text {
			text = paint.color
		}
	}
	testing.expect_value(t, surfaces, 5, loc=loc)
	return
}

tooltip_theme_test_expect :: proc(t: ^testing.T, rt: ^Runtime, background, border, text: Color, loc := #caller_location) {
	seen_background, seen_border, seen_text := tooltip_theme_test_colors(t, rt, loc)
	testing.expect_value(t, seen_background, background, loc=loc)
	testing.expect_value(t, seen_border, border, loc=loc)
	testing.expect_value(t, seen_text, text, loc=loc)
}

@(test)
test_tooltip_wears_the_theme_of_its_owner :: proc(t: ^testing.T) {
	rt := new_runtime(Rect{0, 0, 320, 200})
	defer destroy_runtime(&rt)
	_ = text_engine_load_font(&rt.text_engine, TOOLTIP_TEST_FONT)
	paper, rule, ink := color_rgb(0xFBF6EC), color_rgb(0xD8CDB8), color_rgb(0x33291C)
	night, edge, glow := color_rgb(0x1C1814), color_rgb(0x4A4036), color_rgb(0xF0E6D8)
	warm := style_theme_register(&rt, tooltip_theme_test_theme(paper, rule, ink))
	dark := style_theme_register(&rt, tooltip_theme_test_theme(night, edge, glow))
	outer, inner := tooltip_theme_test_describe(&rt, {outer=warm, inner=dark})
	if !testing.expect(t, outer != 0 && inner != 0) { return }

	tooltip_theme_test_show(t, &rt, outer)
	tooltip_theme_test_expect(t, &rt, paper, rule, ink)
	tooltip_theme_test_show(t, &rt, inner)
	tooltip_theme_test_expect(t, &rt, night, edge, glow)
}

@(test)
test_tooltip_without_a_theme_keeps_its_own_colors :: proc(t: ^testing.T) {
	rt := new_runtime(Rect{0, 0, 320, 200})
	defer destroy_runtime(&rt)
	_ = text_engine_load_font(&rt.text_engine, TOOLTIP_TEST_FONT)
	outer, _ := tooltip_theme_test_describe(&rt, {})
	if !testing.expect(t, outer != 0) { return }
	tooltip_theme_test_show(t, &rt, outer)
	tooltip_theme_test_expect(t, &rt, {0.075, 0.09, 0.125, 0.99}, {0.24, 0.29, 0.37, 1}, {0.91, 0.94, 0.98, 1})
}

@(test)
test_visible_tooltip_follows_a_theme_change :: proc(t: ^testing.T) {
	rt := new_runtime(Rect{0, 0, 320, 200})
	defer destroy_runtime(&rt)
	_ = text_engine_load_font(&rt.text_engine, TOOLTIP_TEST_FONT)
	paper, rule, ink := color_rgb(0xFBF6EC), color_rgb(0xD8CDB8), color_rgb(0x33291C)
	night, edge, glow := color_rgb(0x1C1814), color_rgb(0x4A4036), color_rgb(0xF0E6D8)
	first := style_theme_register(&rt, tooltip_theme_test_theme(paper, rule, ink))
	second := style_theme_register(&rt, tooltip_theme_test_theme(night, edge, glow))
	outer, _ := tooltip_theme_test_describe(&rt, {outer=first})
	if !testing.expect(t, outer != 0) { return }
	tooltip_theme_test_show(t, &rt, outer)
	tooltip_theme_test_expect(t, &rt, paper, rule, ink)

	// The application describes the control in another theme.
	invalidate_window(&rt, "theme switched")
	_, _ = tooltip_theme_test_describe(&rt, {outer=second})
	testing.expect(t, rt.tooltip.visible && rt.tooltip.target == outer, "a theme change must not dismiss the tooltip")
	tooltip_theme_test_expect(t, &rt, night, edge, glow)
	_ = sparse_display_assert_matches_full(t, &rt, "tooltip after a theme switch")

	// The theme keeps its ID and gets new contents, with no description.
	green, moss, white := color_rgb(0x12301E), color_rgb(0x3C6A4C), color_rgb(0xFFFFFF)
	testing.expect_value(t, style_theme_replace(&rt, second, tooltip_theme_test_theme(green, moss, white)), Style_Theme_Replace_Result.Replaced)
	testing.expect(t, !rt.invalidated, "a palette change needs no description")
	tooltip_theme_test_present(t, &rt)
	testing.expect(t, rt.tooltip.visible)
	tooltip_theme_test_expect(t, &rt, green, moss, white)
	_ = sparse_display_assert_matches_full(t, &rt, "tooltip after a theme replacement")
}

@(test)
test_tooltip_text_and_border_stay_legible :: proc(t: ^testing.T) {
	rt := new_runtime(Rect{0, 0, 320, 200})
	defer destroy_runtime(&rt)
	_ = text_engine_load_font(&rt.text_engine, TOOLTIP_TEST_FONT)
	gray := color_rgb(0x808080)
	// Text that a theme made too faint, and a surface that shows what is under it.
	faint_theme := tooltip_theme_test_theme(gray, color_rgb(0x8A8A8A), color_rgb(0x909090))
	glass_theme := tooltip_theme_test_theme({1, 1, 1, 0.2}, gray, {0, 0, 0, 0.9})
	glass_theme.colors[int(Style_Color_Role.Window_Background)] = {1, 1, 1, 1}
	faint := style_theme_register(&rt, faint_theme)
	glass := style_theme_register(&rt, glass_theme)
	outer, inner := tooltip_theme_test_describe(&rt, {outer=faint, inner=glass})
	if !testing.expect(t, outer != 0 && inner != 0) { return }

	tooltip_theme_test_show(t, &rt, outer)
	background, border, text := tooltip_theme_test_colors(t, &rt)
	testing.expect_value(t, background, gray)
	testing.expect(t, color_contrast_ratio(text, background) >= 4.5, "faint theme text should be replaced")
	testing.expect_value(t, border, color_rgb(0x8A8A8A))
	tooltip_theme_test_show(t, &rt, inner)
	background, _, text = tooltip_theme_test_colors(t, &rt)
	testing.expect_value(t, background, Color{1, 1, 1, 1})
	testing.expect_value(t, text, Color{0, 0, 0, 0.9})

	// Increased contrast, turned on while a tooltip shows, also reaches the border.
	invalidate_window(&rt, "increased contrast")
	_, _ = tooltip_theme_test_describe(&rt, {outer=faint, inner=glass, accessibility={increased_contrast=true}})
	for owner in ([2]Node_ID{inner, outer}) {
		if rt.tooltip.target != owner { tooltip_theme_test_show(t, &rt, owner) }
		background, border, text = tooltip_theme_test_colors(t, &rt)
		testing.expect(t, background.a == 1 && text.a == 1)
		testing.expect(t, color_contrast_ratio(text, background) >= 4.5)
		testing.expect(t, color_contrast_ratio(border, background) >= 3)
	}
	// The colors used without a theme meet the same limits.
	background, border, text = tooltip_colors(&rt, {theme=DEFAULT_STYLE_THEME_ID, accessibility={increased_contrast=true, reduce_transparency=true}})
	testing.expect(t, background.a == 1 && color_contrast_ratio(text, background) >= 4.5 && color_contrast_ratio(border, background) >= 3)
}
