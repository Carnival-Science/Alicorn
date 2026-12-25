package main

import "core:fmt"
import "alicorn:testui/capture"
import ui "alicorn:ui"

// Application state is ordinary Odin data.
App :: struct {
	count: int,
}

// Alicorn retains the interface between updates.
render :: proc(app: ^App, ctx: ^ui.UI) {
	if ui.column(ctx, padding=24, gap=12) {
		ui.text(ctx, "Hello, Alicorn", size=24)
		// A key is unnecessary for this one button at one stable call site.
		if ui.button(ctx, fmt.tprintf("Count: %d", app.count)) {
			app.count += 1
		}
	}
}

main :: proc() {
	app := App{}
	// "--capture out/hello" draws the app to a PNG and describes it in JSON,
	// without a window, when built with -define:ALICORN_CAPTURE=true.
	if capture.command_line(&app, render) { return }
	// ui.run supplies the native window and render loop.
	ui.run(&app, render, title="Alicorn starter", width=720, height=480)
}
