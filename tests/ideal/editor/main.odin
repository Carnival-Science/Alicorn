package main

import "core:fmt"
import ui "alicorn:ui"

Document :: struct { words: int }

App :: struct {
	document: Document,
	preview:  Document,
}

render_document :: proc(document: ^Document, ctx: ^ui.UI) {
	if ui.column(ctx, padding=24, gap=12) {
		ui.text(ctx, fmt.tprintf("%d words", document.words))
		if ui.button(ctx, "Add word") { document.words += 1 }
		if ui.button(ctx, "Close") { ui.close_window(ctx) }
	}
}

render :: proc(app: ^App, ctx: ^ui.UI) {
	if ui.column(ctx, padding=24, gap=12) {
		ui.text(ctx, fmt.tprintf("Main: %d words", app.document.words))
		if ui.button(ctx, "Open preview") {
			_ = ui.open_window(ctx, &app.preview, render_document, title="Preview")
		}
		if ui.button(ctx, "Quit") { ui.quit(ctx) }
	}
}

main :: proc() {
	app: App
	ui.run(&app, render, title="Editor")
}
