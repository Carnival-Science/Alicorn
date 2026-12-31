#+build !js
package alicorn

import "core:fmt"
import "core:strings"
import "core:testing"

@(private="file")
PLAY := button_look("test.transport.play", tinted(.Accent))
@(private="file")
STOP := button_look("test.transport.stop", tinted(.Danger))

@(private="file")
tinted :: proc "contextless" (role: Style_Color_Role) -> Button_Recipe {
	recipe := default_button_recipe(Button_Variant.Toolbar)
	recipe.surface_role = role
	return recipe
}

@(private="file")
draw :: proc(rt: ^Runtime, looks: []Button_Look, theme := DEFAULT_STYLE_THEME_ID, variant := Button_Variant.Default, presentation := Button_Presentation.Default) -> ^Node {
	invalidate_root(rt, "button looks")
	ui, _ := begin_frame(rt)
	container_begin(&ui, .Root, key="root", style=layout_style(.Column))
	scope := style_environment_push(&ui, Style_Environment{theme=theme})
	first: Node_ID
	for look, index in looks {
		id, _ := button_begin(&ui, "Play", key=key_u64(u64(index)+1), style=layout_style(width=80, height=30), variant=variant, look=look, presentation=presentation)
		if index == 0 { first = id }
		button_end(&ui)
	}
	style_environment_pop(&ui, scope)
	container_end(&ui)
	end_frame(&ui)
	return rt.nodes[first]
}

@(private="file")
fill :: proc(node: ^Node) -> Color {
	for command in node.paint { if surface, ok := command.payload.(Surface_Paint); ok { return surface.fill } }
	return {}
}

@(private="file")
role :: proc(role: Style_Color_Role) -> Color { theme := DEFAULT_STYLE_THEME; return theme.colors[int(role)] }

@(test)
test_a_theme_replaces_the_recipe_of_a_look_and_keeps_the_button :: proc(t: ^testing.T) {
	rt := new_runtime(Rect{0, 0, 200, 100})
	defer destroy_runtime(&rt)
	theme := DEFAULT_STYLE_THEME
	id := style_theme_register(&rt, theme)
	node := draw(&rt, {PLAY, STOP}, id)
	testing.expect_value(t, fill(node), role(.Accent))
	testing.expect_value(t, focus_traverse(&rt, .Next), node.id)
	layout, shapes := rt.stats.layout_nodes_visited, rt.stats.text_shape_requests

	overrides := []Button_Look_Override{button_override(PLAY, tinted(.Success))}
	theme.button_looks = overrides
	testing.expect_value(t, style_theme_replace(&rt, id, theme), Style_Theme_Replace_Result.Replaced)
	testing.expect_value(t, style_theme_replace(&rt, id, theme), Style_Theme_Replace_Result.Unchanged)
	overrides[0].recipe.surface_role = .Danger // The Runtime has its own copy.
	kept := draw(&rt, {PLAY, STOP}, id)
	testing.expect(t, kept == node && rt.focused == node.id, "a new appearance must not replace the button")
	testing.expect_value(t, fill(node), role(.Success))
	testing.expect(t, rt.stats.layout_nodes_visited == layout && rt.stats.text_shape_requests == shapes, "a paint-only override must not lay out")
	name, overridden, found := node_button_look(&rt, node.id)
	testing.expect(t, name == "test.transport.play" && overridden && found)

	// A theme with a problem is refused and the one before it stays.
	for bad in ([][]Button_Look_Override{
		{button_override(PLAY, tinted(.Text)), button_override(PLAY, tinted(.Text))},
		{Button_Look_Override{look=0, recipe=tinted(.Text)}},
		{Button_Look_Override{look=PLAY.id}},
	}) {
		theme.button_looks = bad
		testing.expect_value(t, style_theme_replace(&rt, id, theme), Style_Theme_Replace_Result.Rejected)
		testing.expect_value(t, fill(draw(&rt, {PLAY, STOP}, id)), role(.Success))
	}
	testing.expect_value(t, style_theme_register(&rt, theme), Style_Theme_ID(0))
	testing.expect(t, strings.contains(rt.diagnostic, "test.transport.play"), rt.diagnostic)

	// Without an entry the component's own recipe is back.
	theme.button_looks = nil
	testing.expect_value(t, style_theme_replace(&rt, id, theme), Style_Theme_Replace_Result.Replaced)
	testing.expect_value(t, fill(draw(&rt, {PLAY, STOP}, id)), role(.Accent))
}

@(test)
test_changing_a_look_keeps_the_button_and_resolves_again :: proc(t: ^testing.T) {
	rt := new_runtime(Rect{0, 0, 200, 100})
	defer destroy_runtime(&rt)
	node := draw(&rt, {PLAY})
	testing.expect_value(t, focus_traverse(&rt, .Next), node.id)
	_ = process_pointer(&rt, Pointer_Event{kind=.Down, x=5, y=5})
	testing.expect(t, node.pressed)
	layout := rt.stats.layout_nodes_visited
	// The first look has no material; the second does, so what its style depends on differs.
	material := style_material_register(&rt, Style_Material{kind=.Analytic_Relief, bevel_width=1, bevel_strength=0.3})
	raised := tinted(.Danger)
	raised.rest_surface = {defined=true, material=material}
	raised.pressed = {}
	after := draw(&rt, {button_look("test.raised", raised)})
	testing.expect(t, after == node && rt.focused == node.id && node.pressed, "a new look must keep focus and the press")
	testing.expect_value(t, fill(node), role(.Danger))
	testing.expect(t, rt.stats.layout_nodes_visited == layout, "a look is paint only")
	// Back to a built-in variant.
	testing.expect(t, draw(&rt, {Button_Look{}}, variant=.Primary) == node && node.button_look == 0 && node.button_variant == .Primary)
	resolved := rt.stats.style_resolutions
	_ = draw(&rt, {Button_Look{}}, variant=.Primary)
	testing.expect_value(t, rt.stats.style_resolutions, resolved)
}

@(test)
test_many_looks_and_shared_declarations :: proc(t: ^testing.T) {
	runtimes: [2]Runtime
	for &rt in runtimes { rt = new_runtime(Rect{0, 0, 200, 2000}) }
	defer for &rt in runtimes { destroy_runtime(&rt) }
	{
		// The names and recipes are gone before the buttons are drawn again.
		looks := make([]Button_Look, 40)
		defer delete(looks)
		for &look, index in looks { look = button_look(fmt.tprintf("pack_%d.row", index), tinted(.Accent if index%2 == 0 else .Danger)) }
		for &rt in runtimes { _ = draw(&rt, looks) }
		// The second Runtime meets them in another order.
		_ = draw(&runtimes[1], {STOP, PLAY})
		_ = draw(&runtimes[0], {PLAY, STOP})
	}
	for &rt in runtimes {
		testing.expect_value(t, len(rt.button_looks), 42)
		testing.expect_value(t, rt.diagnostic, "")
		testing.expect_value(t, rt.button_looks[7].name, "pack_7.row")
		testing.expect_value(t, fill(draw(&rt, {PLAY})), role(.Accent))
	}
	// Another declaration of the same appearance is the same look.
	same := button_look(strings.concatenate({"test.transport", ".play"}, context.temp_allocator), tinted(.Accent))
	_ = draw(&runtimes[0], {same})
	testing.expect(t, len(runtimes[0].button_looks) == 42 && runtimes[0].diagnostic == "")
	// The same last word in another namespace is another look.
	testing.expect(t, button_look("a.row", {}).id != button_look("b.row", {}).id && button_look("a.b.c", {}).id != button_look("a.b_c", {}).id)
	free_all(context.temp_allocator)
}

@(test)
test_a_look_that_cannot_be_used_is_reported :: proc(t: ^testing.T) {
	collision := button_look("test.other", tinted(.Success))
	collision.id = PLAY.id
	broken := tinted(.Accent)
	broken.hovered.surface_mix = 7
	unknown := tinted(.Accent)
	unknown.rest_surface = {defined=true, material=Material_ID(99)}
	Case :: struct { look: Button_Look, says: string, color: Style_Color_Role }
	for entry in ([]Case{
		{button_look("play", tinted(.Accent)), "namespaced", .Subtle_Surface},
		{button_look("", tinted(.Accent)), "namespaced", .Subtle_Surface},
		{button_look("test.", tinted(.Accent)), "namespaced", .Subtle_Surface},
		{button_look("test.transport.play", tinted(.Danger)), "declared twice", .Accent},
		{collision, "same ID", .Subtle_Surface},
		{button_look("test.broken", broken), "not valid", .Subtle_Surface},
		{button_look("test.foreign", unknown), "material", .Subtle_Surface},
	}) {
		rt := new_runtime(Rect{0, 0, 200, 100})
		_ = draw(&rt, {PLAY})
		testing.expect_value(t, rt.diagnostic, "")
		node := draw(&rt, {entry.look})
		testing.expect(t, strings.contains(rt.diagnostic, entry.says), rt.diagnostic)
		testing.expect_value(t, fill(node), role(entry.color))
		destroy_runtime(&rt)
	}
	rt := new_runtime(Rect{0, 0, 200, 100})
	defer destroy_runtime(&rt)
	node := draw(&rt, {PLAY}, variant=.Danger)
	testing.expect(t, strings.contains(rt.diagnostic, "both the look"), rt.diagnostic)
	testing.expect_value(t, fill(node), role(.Accent))

	// Names made up while the program runs would grow the Runtime forever.
	crowd := make([]Button_Look, BUTTON_LOOK_LIMIT+1)
	defer delete(crowd)
	for &look, index in crowd { look = button_look(fmt.tprintf("row.%d", index), tinted(.Accent)) }
	_ = draw(&rt, crowd)
	testing.expect(t, len(rt.button_looks) == BUTTON_LOOK_LIMIT && strings.contains(rt.diagnostic, "package scope"), rt.diagnostic)
}

@(test)
test_surface_presentation_paints_the_look_and_leaves_the_content :: proc(t: ^testing.T) {
	rt := new_runtime(Rect{0, 0, 200, 100})
	defer destroy_runtime(&rt)
	texts :: proc(node: ^Node) -> (count: int) {
		for command in node.paint { if _, ok := command.payload.(Text_Paint); ok { count += 1 } }
		return
	}
	node := draw(&rt, {PLAY}, presentation=.Surface)
	testing.expect_value(t, fill(node), role(.Accent))
	testing.expect_value(t, texts(node), 0)
	testing.expect_value(t, node.label, "Play")
	_ = focus_traverse(&rt, .Next)
	rt.focus_visible = true
	node = draw(&rt, {PLAY}, presentation=.Surface)
	testing.expect(t, node.focus_paint_count > 0, "the focus ring belongs to the surface")
	testing.expect_value(t, len(draw(&rt, {PLAY}, presentation=.Custom).paint), 0)
	testing.expect_value(t, texts(draw(&rt, {PLAY})), 1)
}

@(test)
test_a_look_follows_accessibility_and_is_named_by_the_inspector :: proc(t: ^testing.T) {
	rt := new_runtime(Rect{0, 0, 200, 100})
	defer destroy_runtime(&rt)
	node := draw(&rt, {PLAY})
	environment := Style_Environment{theme=DEFAULT_STYLE_THEME_ID, accessibility={increased_contrast=true}}
	testing.expect_value(t, style_button_resolve(&rt, environment, .Default, {selected=true}, look=node.button_look).selected_indicator, Button_Indicator.Underline)
	dump := inspect(&rt)
	defer delete(dump)
	testing.expect(t, strings.contains(dump, "button look: name=test.transport.play source=component default"), dump)
}

// An application or a component that needs an appearance of its own declares a
// Button_Look. Numbered variants made packages share a handful of slots (#347).
@(test)
test_button_variants_are_only_the_built_in_ones :: proc(t: ^testing.T) {
	testing.expect_value(t, BUTTON_VARIANT_COUNT, 6)
}
