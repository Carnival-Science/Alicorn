package main

// 02 · Form shows ordinary fields and application-owned values using only
// Alicorn's beginner-facing UI package.

import "core:fmt"
import ui "alicorn:ui"

App :: struct {
	name:      ui.Text_Buffer,
	show_grid: bool,
	gain:      f32,
	clicks:    int,
}

render :: proc(app: ^App, ctx: ^ui.UI) {
	if ui.column(ctx, grow=1, padding=20, gap=12) {
		ui.text(ctx, "A small form", size=24)
		if ui.column(ctx, key="form-settings", height=-1, grow=1, gap=14,
			overflow=.Scroll_Y, label="Settings") {
			ui.text_field(ctx, "Name", &app.name)
			ui.checkbox(ctx, "Show grid", &app.show_grid)
			ui.slider_f32(ctx, "Gain", &app.gain, 0, 1, step=0.05)
			ui.text(ctx, fmt.tprintf("Gain: %.0f%%", app.gain*100))
			ui.text(ctx, fmt.tprintf("Name: %s · grid: %v", app.name.text, app.show_grid),
				text_style={overflow=.Wrap})
		}

		if ui.row(ctx, gap=8) {
			if ui.button(ctx, "Reset", width=100) {
				app.show_grid = true
				app.gain = 0.65
			}
			if ui.button(ctx, fmt.tprintf("Clicks: %d", app.clicks), width=132) {
				app.clicks += 1
			}
		}
	}
}

main :: proc() {
	name, ok := ui.text_buffer("Alicorn")
	if !ok { return }
	app := App{name=name, show_grid=true, gain=0.65}
	defer ui.text_buffer_destroy(&app.name)

	ui.run(&app, render, title="Alicorn Form", width=560, height=460)
}
