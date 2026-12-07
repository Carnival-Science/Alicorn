package main

// Browser fixture for Text_Field editing. It runs through the shipped ui.run
// entry point; tools/test_web_text_editing.js drives it with real keyboard,
// pointer, composition and clipboard events and reads the application's own
// values back from the accessibility tree.

import "core:fmt"
import ui "alicorn:ui"

App :: struct {
	name, locked, read: ui.Text_Buffer,
	services: ui.UI_Host_Services,
	renders: int,
}

app: App

render :: proc(state: ^App, ctx: ^ui.UI) {
	state.renders += 1
	if ui.panel(ctx, grow=1, padding=20, gap=10) {
		ui.text_field(ctx, "Name", &state.name, width=600, height=32)
		// This application refuses every edit of its second value.
		if ui.text_field(ctx, "Locked", &state.locked, width=600, height=32).changed {
			_ = ui.text_buffer_set(&state.locked, "locked value")
		}
		ui.text(ctx, fmt.tprintf("name=[%s]", state.name.text))
		ui.text(ctx, fmt.tprintf("locked=[%s]", state.locked.text))
		ui.text(ctx, fmt.tprintf("renders=[%d]", state.renders))
		ui.text(ctx, fmt.tprintf("read=[%s]", state.read.text))
		if ui.button(ctx, "Read clipboard", width=200, height=32) {
			_ = ui.ui_clipboard_read_text(state.services.clipboard, 1, rawptr(state), read_done)
		}
	}
}

read_done :: proc(data: rawptr, _: ui.UI_Clipboard_Request_ID, result: ui.UI_Clipboard_Result, text: string) {
	state := cast(^App)data
	_ = ui.text_buffer_set(&state.read, text if result == .Success else "failed")
}

on_services :: proc(state: ^App, services: ui.UI_Host_Services) { state.services = services }

main :: proc() {
	app.name, _ = ui.text_buffer("")
	app.locked, _ = ui.text_buffer("locked value")
	app.read, _ = ui.text_buffer("")
	ui.run(&app, render, title="Alicorn text editing fixture", on_services=on_services)
}
