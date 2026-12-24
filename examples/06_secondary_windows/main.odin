package main

// 06 · Secondary Windows opens a second native window with its own state.
// ui.window_open takes the same typed state, render procedure, and callbacks as
// ui.run.

import "core:fmt"
import "core:os"
import ui "alicorn:ui"

App :: struct {
	count:       int,
	open_failed: bool,
	services:    ui.UI_Host_Services,
}

Tool :: struct {
	count:    int,
	services: ui.UI_Host_Services,
}

render :: proc(app: ^App, ctx: ^ui.UI) {
	if ui.column(ctx, grow=1, padding=24, gap=12, clip=true) {
		ui.text(ctx, "Main window", size=24)
		ui.text(ctx, "Open a companion window and compare its independent counter.")
		if ui.button(ctx, "Increment main counter") { app.count += 1 }
		ui.text(ctx, fmt.tprintf("Main counter: %d", app.count))
		if ui.button(ctx, "Open tool window") { app.open_failed = !open_tool(app) }
		if app.open_failed {
			ui.text(ctx, "The host couldn't open a tool window; one may already be open.")
		}
		ui.text(ctx, "Only one tool window can be open at a time; close it before opening another.")
	}
}

render_tool :: proc(tool: ^Tool, ctx: ^ui.UI) {
	if ui.column(ctx, grow=1, padding=24, gap=12, clip=true) {
		ui.text(ctx, "A separate tool window", size=24)
		ui.text(ctx, "This window has its own application state and Runtime.")
		if ui.button(ctx, "Increment tool counter") { tool.count += 1 }
		ui.text(ctx, fmt.tprintf("Tool counter: %d", tool.count))
		if ui.button(ctx, "Close tool window") { ui.ui_window_close(tool.services.windows) }
	}
}

open_tool :: proc(app: ^App) -> bool {
	tool := new(Tool)
	// Exactly one of on_stop and on_open_failed runs for an accepted window, so
	// either one is the place to free its state.
	if ui.window_open(app.services.windows, tool, render_tool, title="Alicorn Tool Window",
		width=480, height=320, on_services=tool_services, on_stop=free_tool, on_open_failed=free_tool) {
		return true
	}
	free(tool)
	return false
}

free_tool :: proc(tool: ^Tool) { free(tool) }

app_services :: proc(app: ^App, services: ui.UI_Host_Services) { app.services = services }

tool_services :: proc(tool: ^Tool, services: ui.UI_Host_Services) { tool.services = services }

main :: proc() {
	app := App{}
	smoke := false
	for argument in os.args {
		if argument == "--smoke" { smoke = true }
	}
	ui.run(&app, render, title="Alicorn · Secondary Windows", width=720, height=480,
		on_services=app_services, smoke=smoke)
}
