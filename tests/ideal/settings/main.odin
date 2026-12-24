package main

import "core:fmt"
import ui "alicorn:ui"

App :: struct {
	name:   ui.Text_Buffer,
	grid:   bool,
	volume: f32,
}

render :: proc(app: ^App, ctx: ^ui.UI) {
	if ui.column(ctx, padding=20, gap=12) {
		ui.text(ctx, "Settings", size=24)
		ui.text_field(ctx, "Name", &app.name)
		ui.checkbox(ctx, "Show grid", &app.grid)
		ui.slider_f32(ctx, "Volume", &app.volume, 0, 1)
		ui.text(ctx, fmt.tprintf("%s at %.0f%%", app.name.text, app.volume*100))
		if ui.button(ctx, "Reset") {
			app.grid, app.volume = true, 0.5
		}
	}
}

main :: proc() {
	name, ok := ui.text_buffer("Untitled")
	if !ok { return }
	app := App{name=name, grid=true, volume=0.5}
	defer ui.text_buffer_destroy(&app.name)
	ui.run(&app, render, title="Settings")
}
