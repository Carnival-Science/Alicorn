package testui

// Issue #308 trial 3: a menu, popup or dialog lives outside the ordinary root, but
// must look like the control or application it belongs to. Each test changes the
// system color scheme while the surface is open, so a theme captured once and
// never refreshed fails.

import "core:testing"
import alicorn "alicorn:runtime"
import ui "alicorn:ui"

Overlay_Theme_App :: struct {
	light, dark, sidebar: alicorn.Style_Theme_ID,
	nested:   bool,
	partial:  bool,
	explicit: bool,
	dialog:   bool,
	opener:   alicorn.Node_ID,
	select_value: u64,
	text:     ui.Text_Buffer,
	disabled_item: bool,
}

overlay_theme_initialize :: proc(data: rawptr, rt: ^alicorn.Runtime) {
	app := cast(^Overlay_Theme_App)data
	register :: proc(rt: ^alicorn.Runtime, surface, text, accent: u32) -> alicorn.Style_Theme_ID {
		Role :: alicorn.Style_Color_Role
		theme := alicorn.DEFAULT_STYLE_THEME
		theme.colors[int(Role.Surface)] = ui.rgb(surface)
		theme.colors[int(Role.Subtle_Surface)] = ui.rgb(surface)
		theme.colors[int(Role.Text)] = ui.rgb(text)
		theme.colors[int(Role.Muted_Text)] = ui.rgb(text)
		theme.colors[int(Role.Accent)] = ui.rgb(accent)
		theme.colors[int(Role.Accent_Hover)] = ui.rgb(accent)
		theme.colors[int(Role.Accent_Pressed)] = ui.rgb(accent)
		theme.colors[int(Role.Accent_Text)] = ui.rgb(text)
		return alicorn.style_theme_register(rt, theme)
	}
	app.light = register(rt, 0xFFFFFF, 0x000000, 0xA0C8FF)
	app.dark = register(rt, 0x101010, 0xFFFFFF, 0x204080)
	app.sidebar = register(rt, 0x204060, 0xFFFFFF, 0x305080)
}

overlay_theme_current :: proc(app: ^Overlay_Theme_App, ctx: ^ui.UI) -> alicorn.Style_Theme_ID {
	return app.light if ui.system_color_scheme(ctx) == .Light else app.dark
}

overlay_theme_render :: proc(app: ^Overlay_Theme_App, ctx: ^ui.UI) {
	if app.partial {
		// One themed card in an otherwise default application.
		ui.text(ctx, "Unthemed")
		if ui.column(ctx) {
			scope := alicorn.style_environment_push(ctx, {theme=app.sidebar})
			ui.text(ctx, "Card")
			alicorn.style_environment_pop(ctx, scope)
		}
		app.opener, _ = alicorn.button_ex(ctx, "Options", style=ui.layout_style(width=120, height=30))
		return
	}
	scope := alicorn.style_environment_push(ctx, {theme=overlay_theme_current(app, ctx)})
	defer alicorn.style_environment_pop(ctx, scope)
	if ui.column(ctx, padding=20, gap=8) {
		if app.nested {
			if ui.column(ctx, key="sidebar") {
				inner := alicorn.style_environment_push(ctx, {theme=app.sidebar})
				defer alicorn.style_environment_pop(ctx, inner)
				app.opener, _ = alicorn.button_ex(ctx, "Options", style=ui.layout_style(width=120, height=30))
			}
		} else {
			app.opener, _ = alicorn.button_ex(ctx, "Options", style=ui.layout_style(width=120, height=30))
		}
		ui.text_field(ctx, "Field", &app.text, height=32)
		options := [2]alicorn.Select_Option{{key=1, label="One"}, {key=2, label="Two"}}
		_ = alicorn.select_control(ctx, "pick", "Pick", options[:], app.select_value, style=ui.layout_style(width=160, height=32))
	}
}

overlay_theme_overlays :: proc(app: ^Overlay_Theme_App, ctx: ^ui.UI) {
	if alicorn.context_menu_begin(ctx, "menu") {
		alicorn.context_menu_item(ctx, alicorn.Action_ID(1), "Rename")
		alicorn.context_menu_separator(ctx)
		alicorn.context_menu_item(ctx, alicorn.Action_ID(2), "Remove", enabled=!app.disabled_item)
		_ = alicorn.context_menu_end(ctx)
	}
	if app.dialog {
		if alicorn.modal_overlay_begin(ctx, "dialog") != 0 {
			defer alicorn.modal_overlay_end(ctx)
			scope: alicorn.Style_Environment_Scope
			if app.explicit { scope = alicorn.style_environment_push(ctx, {theme=app.sidebar}) }
			ui.button(ctx, "Cancel")
			if app.explicit { alicorn.style_environment_pop(ctx, scope) }
		}
	}
}

Overlay_Theme_Handle :: Test_Handle(Overlay_Theme_App)

overlay_theme_open :: proc(t: ^testing.T, app: ^Overlay_Theme_App) -> (h: Overlay_Theme_Handle, ok: bool) {
	app.text, _ = ui.text_buffer("words")
	app.select_value = 1
	status: Status
	h, status = open_host(app, overlay_theme_render, width=500, height=420, initialize=overlay_theme_initialize,
		render_overlays=overlay_theme_overlays)
	ok = testing.expectf(t, status == .Ok, "%v %s", status, hard_error_text(&h)) &&
		testing.expect_value(t, set_appearance(&h, {color_scheme=.Dark}), Status.Ok)
	return
}

// overlay_theme_of reads the theme every semantic control of one role resolved to,
// and checks that they agree.
overlay_theme_of :: proc(t: ^testing.T, h: ^Overlay_Theme_Handle, role: alicorn.Semantic_Role, loc := #caller_location) -> (theme: alicorn.Style_Theme_ID) {
	snapshot := alicorn.semantic_snapshot(h.runtime)
	defer alicorn.semantic_snapshot_destroy(&snapshot)
	found := 0
	for node in snapshot.nodes {
		if node.role != role || node.visual_node == 0 { continue }
		current := h.runtime.nodes[node.visual_node].style_environment.theme
		testing.expect(t, found == 0 || current == theme, "one surface mixes themes", loc=loc)
		theme = current
		found += 1
	}
	testing.expectf(t, found > 0, "no %v is shown", role, loc=loc)
	return
}

overlay_theme_panel_color :: proc(h: ^Overlay_Theme_Handle) -> alicorn.Color {
	return h.runtime.nodes[h.runtime.context_menu.panel].color
}

overlay_theme_open_menu :: proc(h: ^Overlay_Theme_Handle, app: ^Overlay_Theme_App) -> Status {
	info, _ := alicorn.node_info(h.runtime, app.opener)
	_ = alicorn.context_menu_open(h.runtime, info.bounds, app.opener)
	return refresh(h)
}

@(test)
test_context_menu_wears_its_openers_theme_and_follows_a_live_change :: proc(t: ^testing.T) {
	app := Overlay_Theme_App{disabled_item=true}
	h, ok := overlay_theme_open(t, &app)
	defer { close(&h); ui.text_buffer_destroy(&app.text) }
	if !ok || !testing.expect_value(t, overlay_theme_open_menu(&h, &app), Status.Ok) { return }
	testing.expect_value(t, overlay_theme_of(t, &h, .Menu_Item), app.dark)
	testing.expect_value(t, overlay_theme_panel_color(&h), ui.rgb(0x101010))

	testing.expect_value(t, set_appearance(&h, {color_scheme=.Light}), Status.Ok)
	testing.expect(t, alicorn.context_menu_is_open(h.runtime), "the menu stays open")
	testing.expect_value(t, overlay_theme_of(t, &h, .Menu_Item), app.light)
	testing.expect_value(t, overlay_theme_panel_color(&h), ui.rgb(0xFFFFFF))
	testing.expect_value(t, last_turn(&h).work.descriptions_emitted > 0, true)
}

@(test)
test_context_menu_uses_the_nested_scope_it_was_opened_in :: proc(t: ^testing.T) {
	app := Overlay_Theme_App{nested=true}
	h, ok := overlay_theme_open(t, &app)
	defer { close(&h); ui.text_buffer_destroy(&app.text) }
	if !ok || !testing.expect_value(t, overlay_theme_open_menu(&h, &app), Status.Ok) { return }
	testing.expect_value(t, overlay_theme_of(t, &h, .Menu_Item), app.sidebar)
	alicorn.context_menu_close(h.runtime)
	_ = refresh(&h)

	// A pointer menu over the nested scope uses it even when focus is elsewhere,
	// and one over the application's background uses the application's theme.
	info, _ := alicorn.node_info(h.runtime, app.opener)
	_ = alicorn.context_menu_open(h.runtime, {info.bounds.x+5, info.bounds.y+5, 0, 0})
	_ = refresh(&h)
	testing.expect_value(t, overlay_theme_of(t, &h, .Menu_Item), app.sidebar)
	alicorn.context_menu_close(h.runtime)
	_ = refresh(&h)
	_ = alicorn.context_menu_open(h.runtime, {480, 400, 0, 0})
	_ = refresh(&h)
	testing.expect_value(t, overlay_theme_of(t, &h, .Menu_Item), app.dark)
}

@(test)
test_editing_menu_and_select_follow_a_live_change :: proc(t: ^testing.T) {
	app: Overlay_Theme_App
	h, ok := overlay_theme_open(t, &app)
	defer { close(&h); ui.text_buffer_destroy(&app.text) }
	if !ok { return }
	field := find(&h, {role=.Text_Field, match_role=true})
	defer destroy_find_result(&field)
	testing.expect_value(t, click(&h, &field.element), Status.Ok)
	bounds := field.element.bounds
	testing.expect_value(t, click_at(&h, bounds.x+10, bounds.y+10, alicorn.POINTER_BUTTON_SECONDARY), Status.Ok)
	testing.expect_value(t, overlay_theme_of(t, &h, .Menu_Item), app.dark)
	testing.expect_value(t, set_appearance(&h, {color_scheme=.Light}), Status.Ok)
	testing.expect_value(t, overlay_theme_of(t, &h, .Menu_Item), app.light)
	testing.expect_value(t, overlay_theme_panel_color(&h), ui.rgb(0xFFFFFF))
	alicorn.context_menu_close(h.runtime)
	_ = refresh(&h)

	combo := find(&h, {role=.Combo_Box, match_role=true})
	defer destroy_find_result(&combo)
	testing.expect_value(t, click(&h, &combo.element), Status.Ok)
	testing.expect_value(t, overlay_theme_of(t, &h, .List_Box_Option), app.light)
	testing.expect_value(t, set_appearance(&h, {color_scheme=.Dark}), Status.Ok)
	testing.expect_value(t, overlay_theme_of(t, &h, .List_Box_Option), app.dark)
	testing.expect_value(t, overlay_theme_panel_color(&h), ui.rgb(0x101010))
}

@(test)
test_dialog_wears_the_application_theme_unless_told_otherwise :: proc(t: ^testing.T) {
	app := Overlay_Theme_App{dialog=true, nested=true}
	h, ok := overlay_theme_open(t, &app)
	defer { close(&h); ui.text_buffer_destroy(&app.text) }
	if !ok { return }
	dialog_theme :: proc(h: ^Overlay_Theme_Handle) -> alicorn.Style_Theme_ID {
		cancel := find(h, {name="Cancel", match_name=true})
		defer destroy_find_result(&cancel)
		return h.runtime.nodes[cancel.element.visual_node].style_environment.theme
	}
	testing.expect_value(t, dialog_theme(&h), app.dark)
	testing.expect_value(t, set_appearance(&h, {color_scheme=.Light}), Status.Ok)
	testing.expect_value(t, dialog_theme(&h), app.light)
	app.explicit = true
	_ = refresh(&h)
	testing.expect_value(t, dialog_theme(&h), app.sidebar)

	// A theme that covers only part of the window is not the application's.
	app.explicit, app.partial = false, true
	_ = refresh(&h)
	testing.expect_value(t, dialog_theme(&h), alicorn.DEFAULT_STYLE_THEME_ID)
}

// overlay_theme_painted checks the pixels-to-be rather than the resolved theme:
// every label inside the menu uses ink from the expected side of the scale, and
// nothing in the menu is filled with the other scheme's surface.
overlay_theme_painted :: proc(t: ^testing.T, h: ^Overlay_Theme_Handle, light: bool, state: string, loc := #caller_location) {
	view, ok := alicorn.paint_display_list(h.runtime)
	if !testing.expect(t, ok, loc=loc) { return }
	panel := h.runtime.context_menu.panel_bounds
	labels := 0
	for command in view.commands {
		if !alicorn.rect_contains(panel, command.bounds.x+1, command.bounds.y+1) { continue }
		#partial switch paint in command.payload {
		case alicorn.Text_Paint:
			brightness := (paint.color.r+paint.color.g+paint.color.b)/3
			testing.expectf(t, (brightness < 0.5) == light, "%s: label ink %v, light=%v", state, paint.color, light, loc=loc)
			labels += 1
		case alicorn.Surface_Paint:
			wrong := ui.rgb(0x101010) if light else ui.rgb(0xFFFFFF)
			testing.expectf(t, paint.fill != wrong, "%s: a surface kept the other scheme's color", state, loc=loc)
		}
	}
	testing.expectf(t, labels >= 2, "%s: the menu paints its labels", state, loc=loc)
}

@(test)
test_context_menu_item_states_paint_in_the_openers_theme :: proc(t: ^testing.T) {
	app := Overlay_Theme_App{disabled_item=true}
	h, ok := overlay_theme_open(t, &app)
	defer { close(&h); ui.text_buffer_destroy(&app.text) }
	if !ok || !testing.expect_value(t, overlay_theme_open_menu(&h, &app), Status.Ok) { return }
	for light in ([2]bool{false, true}) {
		scheme := alicorn.Color_Scheme.Light if light else alicorn.Color_Scheme.Dark
		testing.expect_value(t, set_appearance(&h, {color_scheme=scheme}), Status.Ok)
		overlay_theme_painted(t, &h, light, "keyboard active, with a disabled item")

		item := find(&h, {role=.Menu_Item, match_role=true, name="Rename", match_name=true})
		defer destroy_find_result(&item)
		x, y := item.element.bounds.x+20, item.element.bounds.y+10
		testing.expect_value(t, step(&h, {kind=.Pointer, pointer={kind=.Move, x=x, y=y}}), Status.Ok)
		overlay_theme_painted(t, &h, light, "hovered")
		testing.expect_value(t, step(&h, {kind=.Pointer, pointer={kind=.Down, x=x, y=y, button=alicorn.POINTER_BUTTON_PRIMARY}}), Status.Ok)
		overlay_theme_painted(t, &h, light, "pressed")
		testing.expect_value(t, step(&h, {kind=.Pointer, pointer={kind=.Move, x=2, y=2}}), Status.Ok)
		testing.expect_value(t, step(&h, {kind=.Pointer, pointer={kind=.Up, x=2, y=2, button=alicorn.POINTER_BUTTON_PRIMARY}}), Status.Ok)
		if !alicorn.context_menu_is_open(h.runtime) { _ = overlay_theme_open_menu(&h, &app) }
	}
}
