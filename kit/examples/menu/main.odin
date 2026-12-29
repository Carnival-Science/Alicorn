package main

// Menu example: an anchored dropdown with checked, disabled, separator, and
// shortcut rows. The application owns command dispatch and menu contents.
//
// Run:
//   odin run examples/menu -collection:alicorn=/path/to/alicorn
//   ./out/menu_example.exe --smoke

import "core:fmt"
import "core:os"
import ui "alicorn:ui"
import menu "../../menu"

App :: struct {
	view:  menu.State,
	items: [6]menu.Item,
	show_grid: bool,
	status: string,
	smoke:  bool,
}

ITEMS :: [6]menu.Item{
	{key=1, label="Rename", shortcut="F2"},
	{key=2, label="Duplicate", shortcut="Ctrl+D"},
	{key=3, kind=.Separator},
	{key=4, label="Show grid", checked=true},
	{key=5, label="Archive", disabled=true},
	{key=6, label="Delete", shortcut="Del"},
}

render :: proc(app: ^App, ctx: ^ui.UI) {
	if ui.panel(ctx, key=ui.key_string("menu-example-root"), width=-1, height=-1,
		grow=1, padding=24, gap=12,
		fill=ui.style_color(ctx, .Window_Background), label="menu-example-root") {
		_ = ui.text(ctx, "Menu", size=26)
		_ = ui.text(ctx, "Anchored, component-owned dropdown. Escape and outside clicks close it; focus returns to the trigger.",
			size=13, color=ui.style_color(ctx, .Muted_Text))
		if ui.row(ctx, key=ui.key_string("menu-example-trigger-row"), width=-1, height=40, align=.Center) {
			_ = menu.trigger(ctx, &app.view, "Actions", menu.Options{accessible_label="Actions"},
				key=ui.key_string("menu-example-trigger"))
		}
		_ = ui.text(ctx, app.status, size=13, color=ui.style_color(ctx, .Muted_Text))
	}
}

render_overlays :: proc(app: ^App, ctx: ^ui.UI) {
	options := menu.DEFAULT_OPTIONS
	options.accessible_label = "Actions"
	visible, chosen := menu.popup_begin(ctx, &app.view, app.items[:],
		options, key=ui.key_string("menu-example-popup"), instance_id=7301, style=menu.DEFAULT_STYLE)
	if !visible {
		if chosen != 0 { apply(app, chosen) }
		return
	}
	for item, index in app.items {
		if menu.item(ctx, &app.view, item, index) { apply(app, item.key) }
	}
	menu.popup_end(ctx, &app.view)
}

apply :: proc(app: ^App, key: u64) {
	switch key {
	case 1: app.status = "Rename proposed."
	case 2: app.status = "Duplicate proposed."
	case 4:
		app.show_grid = !app.show_grid
		app.items[3].checked = app.show_grid
		app.status = "Grid toggled."
	case 6: app.status = "Delete proposed."
	}
}

stop :: proc(app: ^App) {
	if app.smoke {
		fmt.println("menu_smoke", "grid", app.show_grid, "idle", true)
	}
}

main :: proc() {
	smoke := false
	for argument in os.args {
		if argument == "--smoke" { smoke = true }
	}
	app := App{items=ITEMS, status="Open the menu to choose a command.", smoke=smoke}
	program := ui.Program(App){render=render, render_overlays=render_overlays, on_stop=stop}
	ui.run(&app, program, title="Alicorn - Menu", width=760, height=460, smoke=smoke)
}
