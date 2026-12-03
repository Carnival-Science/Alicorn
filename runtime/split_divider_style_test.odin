#+build !js
package alicorn

import "core:testing"

split_divider_style_test_theme :: proc() -> Style_Theme {
	theme := DEFAULT_STYLE_THEME
	theme.colors[int(Style_Color_Role.Border)] = Color{0.18, 0.22, 0.27, 1}
	theme.colors[int(Style_Color_Role.Accent)] = Color{0.35, 0.42, 0.50, 1}
	theme.colors[int(Style_Color_Role.Accent_Hover)] = Color{0.72, 0.40, 0.18, 1}
	theme.colors[int(Style_Color_Role.Accent_Pressed)] = Color{0.88, 0.58, 0.24, 1}
	theme.colors[int(Style_Color_Role.Danger)] = Color{0.72, 0.12, 0.18, 1}
	return theme
}

split_divider_style_test_describe :: proc(
	rt: ^Runtime,
	theme: Style_Theme_ID = 0,
	role: Semantic_Surface_Color_Role = Style_Color_Role.Border,
	color := NO_BACKGROUND_COLOR,
) -> (split_id, divider_id: Node_ID) {
	invalidate_root(rt, "themeable Split divider fixture")
	ui, build := begin_frame(rt)
	if !build { return }
	container_begin(&ui, .Root, key=key_string("split-divider-style-root"), style=layout_style(.Column, width=300, height=100))
	scope := Style_Environment_Scope{}
	if theme != 0 { scope = style_environment_push(&ui, Style_Environment{theme=theme}) }
	split := split_begin(
		&ui,
		key_string("split-divider-style-split"),
		.Horizontal,
		120,
		min_first=40,
		min_second=40,
		style=layout_style(.Row, width=280, height=80, clip=true),
	)
	split_id = split.id
	if split.id != 0 {
		_ = split_first_begin(&ui, split, style=layout_style(.Column, grow=1, clip=true))
		split_first_end(&ui, split)
		divider_id = split_divider(&ui, split, thickness=2, hit_size=10, role=role, color=color)
		_ = split_second_begin(&ui, split, style=layout_style(.Column, grow=1, clip=true))
		split_second_end(&ui, split)
		split_end(&ui, split)
	}
	if scope.active { style_environment_pop(&ui, scope) }
	container_end(&ui)
	end_frame(&ui)
	return
}

split_divider_style_test_paint_color :: proc(rt: ^Runtime, id: Node_ID) -> (color: Color, found: bool) {
	if rt == nil { return }
	node, node_found := rt.nodes[id]
	if !node_found || node == nil { return }
	for command in node.paint {
		if color, found = paint_surface_color(command); found { return }
	}
	return {}, false
}

@(test)
test_split_divider_uses_theme_role_and_explicit_resting_overrides :: proc(t: ^testing.T) {
	rt := new_runtime(Rect{0, 0, 300, 100})
	defer destroy_runtime(&rt)
	theme := split_divider_style_test_theme()
	theme_id := style_theme_register(&rt, theme)
	if !testing.expect(t, theme_id != 0, "the split fixture theme should register") { return }

	split_id, divider_id := split_divider_style_test_describe(&rt)
	divider := rt.nodes[divider_id]
	if !testing.expect(t, split_id != 0 && divider != nil, "the default Split fixture should retain its divider") { return }
	default_color, default_painted := split_divider_style_test_paint_color(&rt, divider_id)
	expected_border := style_environment_color(&rt, divider.style_environment, .Border)
	default_bounds := divider.bounds
	default_hit_bounds := layout_node_finalized_geometry(&rt, divider_id).hit_bounds
	testing.expect(t, divider.style_environment.theme == DEFAULT_STYLE_THEME_ID && default_painted && default_color == expected_border,
		"an uncustomized divider should resolve the default theme's Border role")

	_, scoped_divider := split_divider_style_test_describe(&rt, theme_id)
	scoped_color, scoped_painted := split_divider_style_test_paint_color(&rt, scoped_divider)
	scoped_node := rt.nodes[scoped_divider]
	scoped_border := style_environment_color(&rt, scoped_node.style_environment, .Border)
	testing.expect(t, scoped_divider == divider_id && scoped_node.style_environment.theme == theme_id &&
		scoped_painted && scoped_color == scoped_border && scoped_color != default_color,
		"a divider inside a scoped style environment should inherit that theme's Border role")

	_, role_divider := split_divider_style_test_describe(&rt, theme_id, Style_Color_Role.Accent)
	role_color, role_painted := split_divider_style_test_paint_color(&rt, role_divider)
	role_node := rt.nodes[role_divider]
	expected_accent := style_environment_color(&rt, role_node.style_environment, .Accent)
	testing.expect(t, role_divider == divider_id && role_painted && role_color == expected_accent &&
		role_node.bounds == default_bounds && layout_node_finalized_geometry(&rt, role_divider).hit_bounds == default_hit_bounds,
		"an explicit semantic role should replace the default Border role while retaining divider identity")

	explicit := Color{0.14, 0.58, 0.49, 1}
	_, color_divider := split_divider_style_test_describe(&rt, theme_id, Style_Color_Role.Danger, explicit)
	color, color_painted := split_divider_style_test_paint_color(&rt, color_divider)
	color_node := rt.nodes[color_divider]
	expected_explicit := style_accessibility_color(color_node.style_environment, explicit)
	testing.expect(t, color_divider == divider_id && color_painted && color == expected_explicit &&
		color_node.bounds == default_bounds && layout_node_finalized_geometry(&rt, color_divider).hit_bounds == default_hit_bounds,
		"an explicit color should take precedence over its supplied semantic role")
	_ = split_id
}

@(test)
test_split_divider_theme_replacement_repaints_without_layout :: proc(t: ^testing.T) {
	rt := new_runtime(Rect{0, 0, 300, 100})
	defer destroy_runtime(&rt)
	theme := split_divider_style_test_theme()
	theme_id := style_theme_register(&rt, theme)
	if !testing.expect(t, theme_id != 0, "the split replacement theme should register") { return }
	_, divider_id := split_divider_style_test_describe(&rt, theme_id)
	divider := rt.nodes[divider_id]
	original := divider.bounds
	initial, initial_painted := split_divider_style_test_paint_color(&rt, divider_id)
	layout_before := rt.stats.layout_nodes_visited
	measure_before := rt.stats.measure_requests
	shapes_before := rt.stats.text_shape_requests
	paint_before := rt.stats.paint_nodes_visited

	replacement := theme
	replacement.colors[int(Style_Color_Role.Border)] = Color{0.76, 0.68, 0.28, 1}
	testing.expect(t, style_theme_replace(&rt, theme_id, replacement) == .Replaced,
		"the registered theme should accept a Border-only replacement")
	update_paint(&rt)
	updated, updated_painted := split_divider_style_test_paint_color(&rt, divider_id)
	divider = rt.nodes[divider_id]
	expected := style_environment_color(&rt, divider.style_environment, .Border)
	testing.expect(t, initial_painted && updated_painted && updated != initial && updated == expected,
		"theme replacement should invalidate the retained semantic-style cache and repaint with the new Border color")
	testing.expect(t, divider.bounds == original && rt.stats.layout_nodes_visited == layout_before &&
		rt.stats.measure_requests == measure_before && rt.stats.text_shape_requests == shapes_before,
		"a paint-only theme replacement should preserve divider bounds without layout, measurement, or text shaping")
	testing.expect(t, rt.stats.paint_nodes_visited > paint_before,
		"a theme replacement should repaint the affected divider")
}

@(test)
test_split_divider_pointer_states_restore_theme_color_and_keep_hit_area :: proc(t: ^testing.T) {
	rt := new_runtime(Rect{0, 0, 300, 100})
	defer destroy_runtime(&rt)
	theme := split_divider_style_test_theme()
	theme_id := style_theme_register(&rt, theme)
	if !testing.expect(t, theme_id != 0, "the split interaction theme should register") { return }
	explicit := Color{0.14, 0.58, 0.49, 1}
	split_id, divider_id := split_divider_style_test_describe(&rt, theme_id, Style_Color_Role.Danger, explicit)
	divider := rt.nodes[divider_id]
	x := divider.bounds.x+divider.bounds.w*0.5
	y := divider.bounds.y+divider.bounds.h*0.5
	initial_position := rt.nodes[split_id].split_position

	geometry := layout_node_finalized_geometry(&rt, divider_id)
	testing.expect(t, geometry.hit_bounds.w >= 10 && geometry.hit_bounds.w > divider.bounds.w,
		"the divider's interactive hit area should remain wider than its painted line")

	_ = process_pointer(&rt, Pointer_Event{kind=.Move, x=x, y=y})
	update_paint(&rt)
	hover, hover_painted := split_divider_style_test_paint_color(&rt, divider_id)
	testing.expect(t, hover_painted && hover == theme.colors[int(Style_Color_Role.Accent_Hover)],
		"hover should resolve Accent_Hover even when the resting appearance is explicitly colored")

	_ = process_pointer(&rt, Pointer_Event{kind=.Down, x=x, y=y, button=POINTER_BUTTON_PRIMARY})
	update_paint(&rt)
	pressed, pressed_painted := split_divider_style_test_paint_color(&rt, divider_id)
	testing.expect(t, pressed_painted && pressed == theme.colors[int(Style_Color_Role.Accent_Pressed)] &&
		rt.nodes[split_id].split_dragging,
		"pressing the divider should use Accent_Pressed and preserve the existing split drag owner")

	_ = process_pointer(&rt, Pointer_Event{kind=.Move, x=x+3, y=y})
	update_paint(&rt)
	dragged, dragged_painted := split_divider_style_test_paint_color(&rt, divider_id)
	testing.expect(t, dragged_painted && dragged == theme.colors[int(Style_Color_Role.Accent_Pressed)] &&
		rt.nodes[split_id].split_position != initial_position,
		"a captured drag should retain pressed feedback while resizing the split")

	_ = process_pointer(&rt, Pointer_Event{kind=.Up, x=x+3, y=y, button=POINTER_BUTTON_PRIMARY})
	update_paint(&rt)
	released, released_painted := split_divider_style_test_paint_color(&rt, divider_id)
	testing.expect(t, released_painted && released == theme.colors[int(Style_Color_Role.Accent_Hover)] &&
		!rt.nodes[split_id].split_dragging && !rt.nodes[divider_id].pressed,
		"release over the divider should leave hover feedback and clear pressed/dragging state")

	_ = process_pointer(&rt, Pointer_Event{kind=.Move, x=-20, y=-20})
	update_paint(&rt)
	restored, restored_painted := split_divider_style_test_paint_color(&rt, divider_id)
	testing.expect(t, restored_painted && restored == style_accessibility_color(divider.style_environment, explicit),
		"pointer exit should restore the explicit resting color without stale hover or pressed cache output")
	final_geometry := layout_node_finalized_geometry(&rt, divider_id)
	testing.expect(t, final_geometry.hit_bounds.w >= 10 && final_geometry.hit_bounds.w > divider.bounds.w,
		"interaction feedback and resizing should not collapse the divider's independent hit target")
}
