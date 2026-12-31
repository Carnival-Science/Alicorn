package button_looks_fixture

// Issue #347: looks from Kit, two independent components and an application, in
// one window with several themes. None of them knows about the others.

import "core:fmt"
import "core:testing"
import alicorn "alicorn:runtime"
import palette "alicorn:kit/palette_parts"
import tree "alicorn:kit/tree_view"
import ui "alicorn:ui"
import "mixer"
import "transport"

APP_LOOKS :: 17

App :: struct {
	looks:   [APP_LOOKS]ui.Button_Look,
	palette: palette.State,
	tree:    tree.State,
}

ITEMS := [1]palette.Item{{id=1, title="Open"}}
FILES := [1]tree.Item{{id=1, label="main.odin"}}

describe :: proc(app: ^App, rt: ^alicorn.Runtime, themes: []alicorn.Style_Theme_ID) {
	alicorn.invalidate_root(rt, "looks fixture")
	ctx, _ := alicorn.begin_frame(rt)
	alicorn.container_begin(&ctx, .Root, key="root", style=ui.layout_style(.Column))
	for theme in themes {
		scope := alicorn.style_environment_push(&ctx, alicorn.Style_Environment{theme=theme})
		if ui.column(&ctx, key=ui.key_u64(u64(theme)), width=200) {
			_ = transport.row(&ctx, "Play")
			_ = mixer.row(&ctx, "Mute")
			for look, index in app.looks { _ = ui.button(&ctx, "Own", key=ui.key_u64(u64(index)+1), look=look, width=40, height=20) }
		}
		alicorn.style_environment_pop(&ctx, scope)
	}
	scope := alicorn.style_environment_push(&ctx, alicorn.Style_Environment{theme=themes[len(themes)-1]})
	visible := [1]palette.Match{{item_index=0}}
	_ = palette.results(&ctx, &app.palette, ITEMS[:], visible[:], ui.key_string("palette"))
	_ = tree.build(&ctx, &app.tree, tree.Window{total_count=1, revision=1, items=FILES[:]}, ui.key_string("tree"), {selection_enabled=true})
	alicorn.style_environment_pop(&ctx, scope)
	alicorn.container_end(&ctx)
	alicorn.end_frame(&ctx)
}

fill :: proc(rt: ^alicorn.Runtime, look: string, theme: alicorn.Style_Theme_ID) -> (color: alicorn.Color, source: string) {
	for id, node in rt.nodes {
		if !node.active || node.style_environment.theme != theme { continue }
		name, overridden, found := alicorn.node_button_look(rt, id)
		if !found || name != look { continue }
		source = "theme" if overridden else "component"
		for command in node.paint { if surface, ok := command.payload.(alicorn.Surface_Paint); ok { return surface.fill, source } }
	}
	return
}

tinted :: proc(look: ui.Button_Look, role: alicorn.Style_Color_Role) -> ui.Button_Look_Override {
	recipe := ui.default_button_recipe(look)
	recipe.surface_role = role
	recipe.surface_visible = true
	recipe.selected = {}
	return ui.button_override(look, recipe)
}

@(test)
test_independent_looks_share_a_window_and_its_themes :: proc(t: ^testing.T) {
	app := App{}
	for &look, index in app.looks {
		recipe := alicorn.default_button_recipe(alicorn.Button_Variant.Primary)
		recipe.shape = {kind=.Rounded_Rectangle, corner_radius=f32(index)}
		look = ui.button_look(fmt.tprintf("fixture.app.%d", index), recipe)
	}
	rt := alicorn.new_runtime(alicorn.Rect{0, 0, 400, 2400})
	defer alicorn.destroy_runtime(&rt)
	plain := alicorn.DEFAULT_STYLE_THEME
	one, two := plain, plain
	one.button_looks = []ui.Button_Look_Override{tinted(transport.ROW, .Success)}
	two.button_looks = []ui.Button_Look_Override{tinted(mixer.ROW, .Text), tinted(palette.ROW, .Text), tinted(tree.ROW, .Text)}
	themes := []alicorn.Style_Theme_ID{alicorn.style_theme_register(&rt, plain), alicorn.style_theme_register(&rt, one), alicorn.style_theme_register(&rt, two)}
	describe(&app, &rt, themes)
	describe(&app, &rt, themes)
	testing.expect_value(t, rt.diagnostic, "")
	testing.expect_value(t, len(rt.button_looks), APP_LOOKS+4)

	Case :: struct { look: string, theme: int, role: alicorn.Style_Color_Role, source: string }
	for entry in ([]Case{
		{"fixture.transport.row", 0, .Accent, "component"}, {"fixture.transport.row", 1, .Success, "theme"}, {"fixture.transport.row", 2, .Accent, "component"},
		{"fixture.mixer.row", 0, .Danger, "component"}, {"fixture.mixer.row", 1, .Danger, "component"}, {"fixture.mixer.row", 2, .Text, "theme"},
		{"fixture.app.16", 1, .Accent, "component"},
		{"kit.palette.row", 2, .Text, "theme"}, {"kit.tree_view.row", 2, .Text, "theme"},
	}) {
		color, source := fill(&rt, entry.look, themes[entry.theme])
		testing.expectf(t, color == plain.colors[int(entry.role)] && source == entry.source, "%v: got %v from %s", entry, color, source)
	}

	// Another palette reaches every look that names roles.
	plain.colors[int(alicorn.Style_Color_Role.Accent)] = alicorn.color_rgb(0x123456)
	testing.expect(t, alicorn.style_theme_replace(&rt, themes[0], plain) == .Replaced)
	describe(&app, &rt, themes)
	color, _ := fill(&rt, "fixture.app.3", themes[0])
	testing.expect_value(t, color, alicorn.color_rgb(0x123456))
}
