package main

import "core:fmt"
import alicorn "alicorn:runtime"
import ui "alicorn:ui"

Completion :: enum { Idle, Pending, Done, Unavailable }

App :: struct {
	buffer: ui.Text_Buffer,
	buffer_ready: bool,
	waker: ui.Application_Waker,
	services: ui.UI_Host_Services,
	work: Native_Work,
	completion: Completion,
	pending_completion: Completion,
	request: ui.UI_Clipboard_Request_ID,
	byte_count: int,
	light_theme: alicorn.Style_Theme_ID,
}

// Package storage survives main returning on the browser target.
app: App

render :: proc(state: ^App, ctx: ^ui.UI) {
	scope := appearance_push(state, ctx)
	defer alicorn.style_environment_pop(ctx, scope)
	if ui.panel(ctx, grow=1, padding=24, gap=12, fill=alicorn.style_color(ctx, .Window_Background)) {
		ui.text(ctx, "Portable app lifetime", size=24)
		if !state.buffer_ready {
			ui.text(ctx, "The text editor could not be initialized.")
			return
		}
		ui.text_field(ctx, "Note", &state.buffer, key="portable-input")
		button_label := "Read clipboard" when ODIN_OS == .JS else "Run background task"
		if ui.button(ctx, button_label, key="complete", state={disabled=state.completion == .Pending}) {
			state.completion = .Pending
			state.request += 1
			when ODIN_OS == .JS {
				if !ui.ui_clipboard_read_text(state.services.clipboard,
					state.request, rawptr(state), browser_complete) {
					state.completion = .Unavailable
				}
			} else {
				native_request(state)
			}
		}
		switch state.completion {
		case .Idle:
		case .Pending: ui.text(ctx, "Waiting for completion…")
		case .Done:
			when ODIN_OS == .JS {
				ui.text(ctx, fmt.tprintf("Clipboard read completed (%d bytes)", state.byte_count))
			} else {
				ui.text(ctx, "Background task completed")
			}
		case .Unavailable: ui.text(ctx, "The request could not be completed.")
		}
	}
}

when ODIN_OS == .JS {
	Native_Work :: struct {}
	browser_complete :: proc(data: rawptr, request: ui.UI_Clipboard_Request_ID,
		result: ui.UI_Clipboard_Result, text: string) {
		state := cast(^App)data
		if result == .Cancelled || request != state.request || state.completion != .Pending { return }
		// The callback borrows text. Keep only the count in application state.
		state.byte_count = len(text)
		state.pending_completion = .Done if result == .Success else .Unavailable
		ui.wake(state.waker)
	}
	browser_wake :: proc(state: ^App, _: ui.Application_Context) {
		if state.pending_completion == .Idle { return }
		state.completion = state.pending_completion
		state.pending_completion = .Idle
	}
}

start :: proc(state: ^App, waker: ui.Application_Waker) {
	state.waker = waker
	state.buffer, state.buffer_ready = ui.text_buffer("Portable state")
}

services :: proc(state: ^App, value: ui.UI_Host_Services) { state.services = value }

stop :: proc(state: ^App) {
	if state.buffer_ready {
		ui.text_buffer_destroy(&state.buffer)
		state.buffer_ready = false
	}
	state.waker = {}
	state.services = {}
}

main :: proc() {
	when ODIN_OS == .JS {
		ui.run(&app, render, title="Alicorn · Portable Lifetime",
			on_initialize=appearance_initialize, on_start=start, on_services=services, on_wake=browser_wake, on_stop=stop)
	} else {
		ui.run(&app, render, title="Alicorn · Portable Lifetime",
			on_initialize=appearance_initialize, on_start=start, on_wake=native_wake, on_stop=stop_and_join)
	}
}
