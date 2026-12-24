package main

import ui "alicorn:ui"

// A reusable component: state comes in by pointer, identity from the caller.
stepper :: proc(ctx: ^ui.UI, label: string, value: ^int, key: ui.UI_Key) {
	if ui.key_scope(ctx, key) {
		if ui.row(ctx, gap=8) {
			ui.text(ctx, label, grow=1)
			if ui.button(ctx, "-", width=32) { value^ -= 1 }
			if ui.button(ctx, "+", width=32) { value^ += 1 }
		}
	}
}

App :: struct { rows, columns: int }

render :: proc(app: ^App, ctx: ^ui.UI) {
	if ui.column(ctx, padding=24, gap=12) {
		stepper(ctx, "Rows", &app.rows, "rows")
		stepper(ctx, "Columns", &app.columns, "columns")
	}
}

main :: proc() {
	app: App
	ui.run(&app, render, title="Component")
}
