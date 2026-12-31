#+build !js
package alicorn

import "core:testing"

@(private="file")
describe :: proc(rt: ^Runtime, theme: Style_Theme_ID, state: Button_State, variant := Button_Variant.Default, look := Button_Look{}) -> ^Node {
	invalidate_root(rt, "outline")
	ui, _ := begin_frame(rt)
	container_begin(&ui, .Root, key="root", style=layout_style(.Column))
	scope := style_environment_push(&ui, Style_Environment{theme=theme})
	id, _ := button_begin(&ui, "", key=key_string("b"), style=layout_style(width=80, height=30), state=state, variant=variant, look=look)
	button_end(&ui)
	style_environment_pop(&ui, scope)
	container_end(&ui)
	end_frame(&ui)
	return rt.nodes[id]
}

@(private="file")
strokes :: proc(node: ^Node) -> (found: [4]Paint_Stroke, count: int) {
	for command in node.paint {
		if surface, ok := command.payload.(Surface_Paint); ok && surface.stroke.width > 0 {
			found[count] = surface.stroke
			count += 1
		}
	}
	return
}

@(test)
test_button_look_has_its_own_recipe_and_outline :: proc(t: ^testing.T) {
	rt := new_runtime(Rect{0, 0, 200, 100})
	defer destroy_runtime(&rt)
	theme := DEFAULT_STYLE_THEME
	recipe := default_button_recipe(Button_Variant.Toolbar)
	recipe.shape = {kind=.Rounded_Rectangle, corner_radius=4}
	recipe.surface_role = .Editor_Background
	recipe.focus_indicator_mode = .Always
	recipe.outline = {width=1, role=.Border, selected=.Accent}
	ROW := button_look("test.row", recipe)
	id := style_theme_register(&rt, theme)
	testing.expect(t, id != 0)
	color :: proc(theme: Style_Theme, role: Style_Color_Role) -> Color { return theme.colors[int(role)] }

	found, count := strokes(describe(&rt, id, {}, look=ROW))
	testing.expect_value(t, count, 1)
	testing.expect_value(t, found[0], Paint_Stroke{color=color(theme, .Border), width=1})
	found, _ = strokes(describe(&rt, id, {selected=true}, look=ROW))
	testing.expect_value(t, found[0].color, color(theme, .Accent))
	// No role for disabled: the ordinary one stays.
	node := describe(&rt, id, {disabled=true}, look=ROW)
	found, _ = strokes(node)
	testing.expect_value(t, found[0].color, color(theme, .Border))

	// The focus indicator is drawn over the outline, not instead of it.
	node = describe(&rt, id, {}, look=ROW)
	testing.expect_value(t, focus_traverse(&rt, .Next), node.id)
	found, count = strokes(describe(&rt, id, {}, look=ROW))
	testing.expect_value(t, count, 2)
	testing.expect_value(t, found[1].color, color(theme, .Focus))

	// Neither the built-in looks nor another application look take it over.
	_, count = strokes(describe(&rt, id, {}, .Toolbar))
	testing.expect(t, count <= 1)
	bad := theme
	bad.button_recipes.recipes[int(Button_Variant.Toolbar)].outline.width = -1
	testing.expect(t, !style_theme_is_valid(bad))
}

@(test)
test_reduced_transparency_keeps_nothing_as_nothing :: proc(t: ^testing.T) {
	environment := Style_Environment{accessibility={reduce_transparency=true}}
	testing.expect_value(t, style_accessibility_color(environment, {1, 1, 1, 0}).a, 0)
	testing.expect_value(t, style_accessibility_color(environment, {1, 1, 1, 0.2}).a, 1)
}
