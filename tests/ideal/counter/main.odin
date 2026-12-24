package main

import "core:fmt"
import ui "alicorn:ui"

App :: struct { count: int }

render :: proc(app: ^App, ctx: ^ui.UI) {
	if ui.column(ctx, padding=24, gap=12) {
		if ui.button(ctx, fmt.tprintf("Count: %d", app.count)) { app.count += 1 }
	}
}

main :: proc() {
	app: App
	ui.run(&app, render, title="Counter")
}
