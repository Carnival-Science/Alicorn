package main

import ui "alicorn:ui"

App :: struct { asking, deleted: bool }

render :: proc(app: ^App, ctx: ^ui.UI) {
	if ui.column(ctx, padding=24, gap=12) {
		ui.text(ctx, "Deleted" if app.deleted else "Take 4")
		if ui.button(ctx, "Delete…") { app.asking = true }
	}
}

overlays :: proc(app: ^App, ctx: ^ui.UI) {
	if ui.dialog(ctx, "Delete take?", &app.asking) {
		ui.text(ctx, "This cannot be undone.")
		if ui.row(ctx, gap=8) {
			if ui.button(ctx, "Cancel") { app.asking = false }
			if ui.button(ctx, "Delete", variant=.Danger) {
				app.asking, app.deleted = false, true
			}
		}
	}
}

program := ui.Program(App){render=render, render_overlays=overlays}

main :: proc() {
	app: App
	ui.run(&app, program, title="Confirm")
}
