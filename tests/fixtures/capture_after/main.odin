package main

import "core:fmt"
import "core:os"
import ui "alicorn:ui"

// A window for tools/validate_capture_after.ps1, which checks that
// --capture-after captures on time on the SDL_GPU host. It stays idle once
// drawn; --active keeps it drawing.

App :: struct { ticks: int }

render :: proc(app: ^App, ctx: ^ui.UI) {
	if ui.column(ctx, padding=24) {
		ui.text(ctx, fmt.tprintf("Ticks: %d", app.ticks))
	}
}

tick :: proc(app: ^App, ctx: ui.Application_Context) {
	app.ticks += 1
	ui.invalidate(ctx)
}

main :: proc() {
	app: App
	program := ui.Program(App){render=render}
	for argument in os.args {
		if argument == "--active" { program.on_tick = tick }
	}
	ui.run(&app, program, title="Capture after", width=480, height=240)
}
