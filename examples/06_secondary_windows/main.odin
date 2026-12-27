package main

// 06 · Secondary Windows opens a second native window with its own state.
// ui.open_window takes the same typed state and program as ui.run. Both windows
// show the main counter: change it in either and Alicorn updates the other.

import "core:fmt"
import "core:os"
import ui "alicorn:ui"

App :: struct {
	count:       int,
	open_failed: bool,
}

Tool :: struct {
	app:   ^App,
	count: int,
}

render :: proc(app: ^App, ctx: ^ui.UI) {
	if ui.column(ctx, grow=1, padding=24, gap=12, clip=true) {
		ui.text(ctx, "Main window", size=24)
		ui.text(ctx, "Open a companion window. It has its own counter and shares this one.")
		if ui.button(ctx, "Increment main counter") { app.count += 1 }
		ui.text(ctx, fmt.tprintf("Main counter: %d", app.count))
		if ui.button(ctx, "Open tool window") { app.open_failed = !open_tool(app, ctx) }
		if app.open_failed {
			ui.text(ctx, "The host couldn't open a tool window; one may already be open.")
		}
		ui.text(ctx, "Only one tool window can be open at a time; close it before opening another.")
	}
}

render_tool :: proc(tool: ^Tool, ctx: ^ui.UI) {
	if ui.column(ctx, grow=1, padding=24, gap=12, clip=true) {
		ui.text(ctx, "A separate tool window", size=24)
		ui.text(ctx, "This window has its own counter and shows the main one.")
		if ui.button(ctx, "Increment tool counter") { tool.count += 1 }
		ui.text(ctx, fmt.tprintf("Tool counter: %d", tool.count))
		if ui.button(ctx, "Increment main counter") { tool.app.count += 1 }
		ui.text(ctx, fmt.tprintf("Main counter: %d", tool.app.count))
		if ui.button(ctx, "Close tool window") { ui.close_window(ctx) }
	}
}

open_tool :: proc(app: ^App, ctx: ^ui.UI) -> bool {
	tool := new(Tool)
	tool.app = app
	// Exactly one of on_stop and on_open_failed runs for an accepted window, so
	// either one is the place to free its state.
	if ui.open_window(ctx, tool, ui.Program(Tool){render=render_tool, on_stop=free_tool, on_open_failed=free_tool},
		title="Alicorn Tool Window", width=480, height=320) {
		return true
	}
	free(tool)
	return false
}

free_tool :: proc(tool: ^Tool) { free(tool) }

main :: proc() {
	app := App{}
	smoke := false
	for argument in os.args {
		if argument == "--smoke" { smoke = true }
	}
	ui.run(&app, render, title="Alicorn · Secondary Windows", width=720, height=480, smoke=smoke)
}
