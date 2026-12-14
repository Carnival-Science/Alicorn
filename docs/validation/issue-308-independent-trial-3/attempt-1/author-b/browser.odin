#+build js wasm32
package main

import alicorn "alicorn:runtime"
import ui "alicorn:ui"

Platform_Work :: struct { finished: bool }

platform_start :: proc(_: ^App) {}
platform_stop :: proc(_: ^App) {}

platform_scheduled_wake :: proc(state: ^App, _: ^alicorn.Runtime, class: alicorn.Scheduled_Wake_Class) {
	if class != .Frequent { return }
	prepare_archive(&state.archive)
	state.work.finished = true
	ui.wake(state.waker)
}

platform_wake :: proc(state: ^App, _: ui.Application_Context) {
	if state.work.finished {
		state.work.finished = false
		state.archive_ready = true
	}
}

@(export)
kiln_browser_preferences :: proc(dark: bool, text_scale: f32) {
	scale := clamp(text_scale, 0.75, 3)
	if app.dark == dark && app.text_scale == scale { return }
	app.dark = dark
	app.text_scale = scale
	ui.wake(app.waker)
}

main :: proc() {
	ui.run(&app, render, title="Kiln Desk", render_overlays=render_overlays,
		on_initialize=initialize, on_services=store_services, on_start=start,
		on_after_frame=begin_archive_after_frame, on_wake=platform_wake,
		on_scheduled_wake=platform_scheduled_wake, on_stop=stop)
}
