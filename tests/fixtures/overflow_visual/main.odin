package main

import "core:fmt"
import ui "alicorn:ui"
import alicorn "alicorn:runtime"

App :: struct { name: ui.Text_Buffer }

render :: proc(app: ^App, ctx: ^ui.UI) {
	if ui.column(ctx, grow=1, padding=24, gap=16) {
		ui.text(ctx, "Panel overflow", size=24)
		ui.text(ctx, "Scroll inside each rounded panel. Click the field to edit.")
		if ui.row(ctx, gap=20) {
			if ui.panel(ctx, key="vertical", width=280, height=260, radius=28,
				fill=alicorn.Color{0.20, 0.28, 0.36, 1},
				stroke=ui.border(2, alicorn.Color{0.94, 0.72, 0.35, 1}),
				overflow=.Scroll_Y, label="Vertical panel") {
				for i in 0..<10 {
					if ui.panel(ctx, key=ui.key_u64(u64(i+1)), height=44,
						fill=alicorn.Color{0.30, 0.52, 0.65, 1}) {
						ui.text(ctx, fmt.tprintf("Row %d", i+1))
					}
				}
				ui.text_field(ctx, "Name", &app.name)
			}
			if ui.panel(ctx, key="both", width=280, height=260, radius=28,
				fill=alicorn.Color{0.20, 0.28, 0.36, 1},
				stroke=ui.border(2, alicorn.Color{0.94, 0.72, 0.35, 1}),
				overflow=.Scroll_Both, label="Two-axis panel") {
				for i in 0..<10 {
					if ui.panel(ctx, key=ui.key_u64(u64(i+1)), width=390, height=44,
						fill=alicorn.Color{0.48, 0.30, 0.42, 1}) {
						ui.text(ctx, fmt.tprintf("Wide row %d", i+1))
					}
				}
			}
		}
	}
}

main :: proc() {
	name, ok := ui.text_buffer("Editable text")
	if !ok { return }
	app := App{name=name}
	defer ui.text_buffer_destroy(&app.name)
	ui.run(&app, render, title="Overflow validation", width=680, height=450)
}
