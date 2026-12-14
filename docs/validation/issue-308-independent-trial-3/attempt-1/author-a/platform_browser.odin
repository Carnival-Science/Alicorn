#+build js wasm32
package main

import alicorn "alicorn:runtime"
import ui "alicorn:ui"

Archive_Work :: struct {
	scheduler: ui.UI_Scheduler,
	complete:  bool,
}

receive_services :: proc(state: ^App, services: ui.UI_Host_Services) {
	state.work.scheduler = services.scheduler
}

read_launch_options :: proc(_: ^App) -> bool { return false }

start_platform :: proc(_: ^App) {}

start_archive :: proc(state: ^App) -> bool {
	// One deadline leaves the first presentation to the host before preparing the records.
	return ui.ui_schedule_after(state.work.scheduler, .Frequent, 50_000_000)
}

scheduled_wake :: proc(state: ^App, _: ^alicorn.Runtime, _: alicorn.Scheduled_Wake_Class) {
	if state.archive != .Preparing { return }
	prepare_archive(state.firings[:])
	state.work.complete = true
	ui.wake(state.waker)
}

receive_wake :: proc(state: ^App, ctx: ui.Application_Context) {
	apply_text_scale(state, cast(^alicorn.Runtime)ctx)
	if state.work.complete {
		state.work.complete = false
		state.archive = .Ready
	}
}

stop_platform :: proc(state: ^App) {
	if state.archive == .Preparing { _ = ui.ui_cancel_scheduled_wake(state.work.scheduler, .Frequent) }
}

@(export)
kiln_browser_appearance :: proc(dark: i32, text_scale: f32) {
	app.dark = dark != 0
	app.text_scale = clamp(text_scale, 0.75, 3)
	ui.wake(app.waker)
}
