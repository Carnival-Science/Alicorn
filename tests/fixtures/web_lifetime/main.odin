package main

// Browser application-lifetime fixture (#305).
//
// It runs through the shipped ui.run entry point on js_wasm32. Odin's `main`
// returns before the browser session starts, so what main allocates, and what
// main's deferred statements release, behave differently from the native
// blocking ui.run. tools/test_web_lifetime.js drives each variant through a
// real browser page and reads the counters below through exported procedures.
//
// Variants (-define:LIFETIME_VARIANT=<name>):
//   portable    package-level state, initialized in main, destroyed in on_stop
//   start_init  package-level state, initialized in on_start, destroyed in on_stop
//   stack_local the unsafe native-looking shape: a local App and defer-destroy
//               in main. The browser ui.run rejects it; this variant is the
//               reproduction of the hazard and the negative control.

import "base:runtime"
import "core:fmt"
import ui "alicorn:ui"

VARIANT :: #config(LIFETIME_VARIANT, "portable")

MAGIC :: u32(0xA11C0DE5)

Counter :: enum {
	Main_Returned,
	Component_Inits,
	Component_Destroys,
	Component_Double_Destroys,
	Buffer_Destroys,
	Starts,
	Stops,
	Renders,
	Wakes,
	Clicks,
	Clipboard_Completions,
	Clipboard_Cancelled,
	Callbacks_After_Stop,
	Invalid_State_Seen,
	Late_Wake_Calls,
}

// The counters outlive the application so a page can read them after shutdown.
counters: [Counter]i32

bump :: proc(counter: Counter) { counters[counter] += 1 }

@(export)
lifetime_counter :: proc "c" (index: i32) -> i32 {
	if index < 0 || int(index) >= len(counters) { return -1 }
	return counters[Counter(index)]
}

@(export)
lifetime_counter_count :: proc "c" () -> i32 { return i32(len(counters)) }

// Component stands for any initialized component that owns memory: a command
// palette, a text-buffer owner, an asset cache. It records every init and
// destroy so a double destruction or a use after destruction is observable.
Component :: struct {
	magic: u32,
	storage: []byte,
}

component_init :: proc(component: ^Component) -> bool {
	storage, err := make([]byte, 64)
	if err != nil { return false }
	component^ = Component{magic=MAGIC, storage=storage}
	bump(.Component_Inits)
	return true
}

component_destroy :: proc(component: ^Component) {
	if component.magic != MAGIC {
		bump(.Component_Double_Destroys)
		return
	}
	delete(component.storage)
	component^ = {}
	bump(.Component_Destroys)
}

App :: struct {
	canary: u32,
	buffer: ui.Text_Buffer,
	component: Component,
	waker: ui.Application_Waker,
	services: ui.UI_Host_Services,
	clipboard_result: ui.UI_Clipboard_Result,
	clipboard_pending: bool,
}

// state_ok reports whether a callback sees live application state, and records
// callbacks that run after on_stop.
state_ok :: proc(state: ^App) -> bool {
	if counters[.Stops] > 0 { bump(.Callbacks_After_Stop) }
	if state == nil || state.canary != MAGIC || state.component.magic != MAGIC {
		bump(.Invalid_State_Seen)
		return false
	}
	return true
}

render :: proc(state: ^App, ctx: ^ui.UI) {
	bump(.Renders)
	ok := state_ok(state)
	if ui.panel(ctx, grow=1, padding=20, gap=10) {
		// Buttons come first so their pixel positions stay fixed for the driver.
		if ui.button(ctx, "Click", width=200, height=32) && ok { bump(.Clicks) }
		if ui.button(ctx, "Read clipboard", width=200, height=32) && ok {
			if ui.ui_clipboard_read_text(state.services.clipboard, 1, rawptr(state), clipboard_done) {
				state.clipboard_pending = true
			}
		}
		if ui.button(ctx, "Wake", width=200, height=32) && ok { ui.wake(state.waker) }
		ui.text(ctx, fmt.tprintf("state=[%s]", "ok" if ok else "invalid"))
		ui.text(ctx, fmt.tprintf("clicks=[%d]", counters[.Clicks]))
		ui.text(ctx, fmt.tprintf("wakes=[%d]", counters[.Wakes]))
		ui.text(ctx, fmt.tprintf("clipboard=[%v]", state.clipboard_result))
		if ok { ui.text(ctx, fmt.tprintf("buffer=[%s]", state.buffer.text)) }
	}
}

clipboard_done :: proc(data: rawptr, _: ui.UI_Clipboard_Request_ID, result: ui.UI_Clipboard_Result, text: string) {
	state := cast(^App)data
	if result == .Cancelled {
		// Cancellation is delivered while the application is still live, before
		// on_stop. It must not wake or otherwise reach past that.
		bump(.Clipboard_Cancelled)
		if counters[.Stops] > 0 { bump(.Callbacks_After_Stop) }
		return
	}
	if !state_ok(state) { return }
	bump(.Clipboard_Completions)
	state.clipboard_pending = false
	state.clipboard_result = result
	_ = ui.text_buffer_set(&state.buffer, text if result == .Success else "")
	ui.wake(state.waker)
}

// on_services runs before on_start, so the start_init variant has not
// initialized its component yet; it only records the services.
on_services :: proc(state: ^App, services: ui.UI_Host_Services) {
	if counters[.Stops] > 0 { bump(.Callbacks_After_Stop) }
	state.services = services
}

on_wake :: proc(state: ^App, ctx: ui.Application_Context) {
	if !state_ok(state) { return }
	bump(.Wakes)
	ui.invalidate(ctx, "lifetime fixture wake adopted")
}

// init_owned acquires everything the application owns.
init_owned :: proc(state: ^App) -> bool {
	buffer, ok := ui.text_buffer("owned buffer")
	if !ok { return false }
	state.buffer = buffer
	if !component_init(&state.component) {
		ui.text_buffer_destroy(&state.buffer)
		return false
	}
	return true
}

// destroy_owned releases it, exactly once.
destroy_owned :: proc(state: ^App) {
	component_destroy(&state.component)
	ui.text_buffer_destroy(&state.buffer)
	bump(.Buffer_Destroys)
}

on_start :: proc(state: ^App, waker: ui.Application_Waker) {
	bump(.Starts)
	state.waker = waker
	when VARIANT == "start_init" {
		if !init_owned(state) { panic("fixture could not initialize its owned state") }
	}
	_ = state_ok(state)
}

on_stop :: proc(state: ^App) {
	// The component and buffer are still live here, so the state check passes.
	_ = state_ok(state)
	destroy_owned(state)
	bump(.Stops)
}

// late_wake models a callback or producer that outlives on_stop and calls the
// retained waker. After shutdown it must be a no-op.
@(export)
lifetime_late_wake :: proc "c" () {
	context = runtime.default_context()
	bump(.Late_Wake_Calls)
	ui.wake(late_waker)
}

// late_waker keeps a copy of the waker that on_start received.
late_waker: ui.Application_Waker

keep_waker :: proc(state: ^App, waker: ui.Application_Waker) {
	late_waker = waker
	on_start(state, waker)
}

when VARIANT == "stack_local" {
	main :: proc() {
		// The native-looking shape. The state is a local and its destruction is
		// deferred to main's return, which in the browser happens before the
		// session has started.
		app := App{canary=MAGIC}
		if !init_owned(&app) { return }
		defer destroy_owned(&app)
		ui.run(&app, render, title="Alicorn lifetime fixture", on_services=on_services, on_wake=on_wake, on_start=keep_waker)
		bump(.Main_Returned)
	}
} else {
	// Package-level: the storage lives for the whole program.
	app: App

	main :: proc() {
		app = App{canary=MAGIC}
		when VARIANT == "portable" {
			if !init_owned(&app) { return }
		}
		ui.run(&app, render, title="Alicorn lifetime fixture",
			on_services=on_services, on_wake=on_wake, on_start=keep_waker, on_stop=on_stop)
		bump(.Main_Returned)
	}
}
