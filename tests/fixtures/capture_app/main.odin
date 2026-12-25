package main

import "core:fmt"
import "alicorn:testui/capture"
import ui "alicorn:ui"

// The smallest application that can draw itself to a file. Built with
// -define:ALICORN_CAPTURE=true, "--capture out/app --click 'Count: 0'" writes
// out/app.png and out/app.json and opens no window.

App :: struct { count: int }

render :: proc(app: ^App, ctx: ^ui.UI) {
	if ui.column(ctx, padding=24, gap=12) {
		ui.text(ctx, "Capture me", size=24)
		if ui.button(ctx, fmt.tprintf("Count: %d", app.count)) { app.count += 1 }
	}
}

main :: proc() {
	app: App
	if capture.command_line(&app, render) { return }
	ui.run(&app, render, title="Capture me", width=720, height=480)
}
