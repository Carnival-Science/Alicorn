package main

// Browser wake-policy fixture (#304).
//
// A page-side producer (a JavaScript timer or promise standing in for a worker)
// publishes a result and requests a wake. on_wake adopts the result and does NOT
// invalidate: the visible text can only change because of wake_update_policy.
// Three counts are kept separately and read through exported procedures:
//
//   Requests   ui.wake calls made by the producer
//   Callbacks  on_wake invocations
//   Renders    descriptions (render calls)
//
// A fourth count, host events posted to the scheduler, is observed page-side.
//   -define:WAKE_POLICY=default   ui.run's default, .Invalidate_Root
//   -define:WAKE_POLICY=explicit  the negative control, .Explicit

import "base:runtime"
import "core:fmt"
import ui "alicorn:ui"

POLICY :: #config(WAKE_POLICY, "default")

Counter :: enum { Requests, Callbacks, Renders }

counters: [Counter]i32

App :: struct {
	pending: i32,
	shown:   i32,
	waker:   ui.Application_Waker,
}

app: App

@(export)
wake_counter :: proc "c" (index: i32) -> i32 {
	if index < 0 || int(index) >= len(counters) { return -1 }
	return counters[Counter(index)]
}

// wake_publish stores a result and requests `count` wakes, as a burst of
// completions would.
@(export)
wake_publish :: proc "c" (value: i32, count: i32) {
	context = runtime.default_context()
	app.pending = value
	for _ in 0..<count {
		counters[.Requests] += 1
		ui.wake(app.waker)
	}
}

render :: proc(state: ^App, ctx: ^ui.UI) {
	counters[.Renders] += 1
	if ui.column(ctx, padding=20, gap=8) {
		ui.text(ctx, fmt.tprintf("result=[%d]", state.shown))
	}
}

on_start :: proc(state: ^App, window: ui.Application_Context) {
	waker := ui.waker(window)
	state.waker = waker
}

// on_wake adopts and returns. It never calls ui.invalidate.
on_wake :: proc(state: ^App, _: ui.Application_Context) {
	counters[.Callbacks] += 1
	state.shown = state.pending
}

main :: proc() {
	when POLICY == "explicit" {
		ui.run(
		&app,
		ui.Program(App){
			render=render, on_start=on_start, on_wake=on_wake, explicit_wake_updates=true,
		},
		title="Alicorn wake policy fixture",
	)
	} else {
		ui.run(
		&app,
		ui.Program(App){
			render=render, on_start=on_start, on_wake=on_wake,
		},
		title="Alicorn wake policy fixture",
	)
	}
}
