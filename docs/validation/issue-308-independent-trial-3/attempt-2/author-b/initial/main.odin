package main

import rt "alicorn:runtime"
import ui "alicorn:ui"

Piece_ID :: enum { None, Celadon_Bowl, Tall_Vase, Tea_Set, Wall_Tiles, Moon_Jar }
PIECE_NAMES := [Piece_ID]string{
	.None = "",
	.Celadon_Bowl = "Celadon bowl",
	.Tall_Vase = "Tall vase",
	.Tea_Set = "Tea set",
	.Wall_Tiles = "Wall tiles",
	.Moon_Jar = "Moon jar",
}

Cone :: enum { Low, Mid, High }
CONE_NAMES := [Cone]string{.Low = "Low", .Mid = "Mid", .High = "High"}

App :: struct {
	potter: ui.Text_Buffer,
	potter_ready: bool,
	order: [5]Piece_ID,
	count: int,
	glazed: [Piece_ID]bool,
	priority: Piece_ID,
	cone: Cone,

	options_nodes: [Piece_ID]rt.Node_ID,
	move_up: int,
	menu_piece: Piece_ID,
	dialog_piece: Piece_ID,
	restore_target: rt.Node_ID,
	restore_retry: bool,

	archive: Archive,
	light_theme, dark_theme: rt.Style_Theme_ID,
	large_text: bool,
}

// Browser callbacks borrow this state after main returns.
app: App

start :: proc(app: ^App, waker: ui.Application_Waker) {
	app.potter, app.potter_ready = ui.text_buffer("Ana Müller — Studio 2")
	app.order = {.Celadon_Bowl, .Tall_Vase, .Tea_Set, .Wall_Tiles, .Moon_Jar}
	app.count = len(app.order)
	app.glazed[.Tea_Set] = true
	app.glazed[.Moon_Jar] = true
	app.cone = .Mid
	app.archive.waker = waker
}

services :: proc(app: ^App, value: ui.UI_Host_Services) {
	app.archive.scheduler = value.scheduler
}

stop :: proc(app: ^App) {
	if app.archive.scheduled {
		_ = ui.ui_cancel_scheduled_wake(app.archive.scheduler, .Frequent)
	}
	join_archive_worker(&app.archive)
	if app.potter_ready { ui.text_buffer_destroy(&app.potter) }
	app^ = {}
}

main :: proc() {
	when ODIN_OS != .JS { app.large_text = large_text_requested() }
	ui.run(&app, render, title="Kiln Desk", width=960, height=680,
		render_overlays=render_overlays, on_initialize=initialize,
		on_start=start, on_services=services, on_scheduled_wake=archive_deadline,
		on_wake=adopt_archive, on_stop=stop)
}
