package main

import "core:sync"
import "core:thread"
import ui "alicorn:ui"

App :: struct {
	waker:  ui.Application_Waker,
	worker: ^thread.Thread,
	mutex:  sync.Mutex,
	ready:  string, // written by the worker
	shown:  string, // owned by the application thread
}

work :: proc(data: rawptr) {
	app := cast(^App)data
	sync.lock(&app.mutex)
	app.ready = "Loaded"
	sync.unlock(&app.mutex)
	ui.wake(app.waker)
}

start :: proc(app: ^App, window: ui.Application_Context) {
	app.waker = ui.waker(window)
	app.worker = thread.create_and_start_with_data(app, work)
}

wake :: proc(app: ^App, _: ui.Application_Context) {
	sync.lock(&app.mutex)
	app.shown = app.ready
	sync.unlock(&app.mutex)
}

stop :: proc(app: ^App) {
	if app.worker == nil { return }
	thread.join(app.worker)
	thread.destroy(app.worker)
}

render :: proc(app: ^App, ctx: ^ui.UI) {
	ui.text(ctx, app.shown if app.shown != "" else "Loading…")
}

program := ui.Program(App){render=render, on_start=start, on_wake=wake, on_stop=stop}

main :: proc() {
	app: App
	ui.run(&app, program, title="Async")
}
