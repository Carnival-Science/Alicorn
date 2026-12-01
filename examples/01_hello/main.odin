package main

import "core:fmt"
import ui "alicorn:ui"

// Application state is ordinary Odin data.
App :: struct {
	count: int,
}

// Alicorn retains the interface between updates.
render :: proc(app: ^App, ctx: ^ui.UI) {
	if ui.column(ctx, padding=24, gap=12) {
		ui.text(ctx, "Hello, Alicorn", size=24)
		// A stable key preserves the button's identity as its label changes.
		if ui.button(
			ctx,
			fmt.tprintf("Count: %d", app.count),
			key=ui.key_string("hello.increment"),
		) {
			app.count += 1
		}
	}
}

main :: proc() {
	app := App{}
	// ui.run supplies the native window and render loop.
	ui.run(&app, render, title="Alicorn starter", width=720, height=480)
}
