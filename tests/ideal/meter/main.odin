package main

import "core:math"
import ui "alicorn:ui"

PERIOD_NS :: 33_000_000

App :: struct {
	meter: ui.Node_ID,
	phase: f32,
}

render :: proc(app: ^App, ctx: ^ui.UI) {
	if ui.column(ctx, grow=1, padding=24, gap=12) {
		ui.text(ctx, "Level")
		app.meter = ui.geometry_surface(ctx, "meter", height=120)
	}
}

start :: proc(_: ^App, window: ui.Application_Context) {
	_ = ui.schedule_after(window, .Frequent, PERIOD_NS)
}

// Only the surface is repainted; the description stays idle.
frame :: proc(app: ^App, window: ui.Application_Context, _: ui.Scheduled_Wake_Class) {
	if bounds, ok := ui.surface_size(window, app.meter); ok {
		level := (math.sin(app.phase) + 1) / 2
		bar := [1]ui.Line_Segment{{
			start={0, bounds.y/2}, end={bounds.x*level, bounds.y/2},
			thickness=8, color=ui.rgb(0x40DBFA),
		}}
		if ui.geometry_update(window, app.meter, bar[:]) { app.phase += 0.16 }
	}
	_ = ui.schedule_after(window, .Frequent, PERIOD_NS)
}

program := ui.Program(App){render=render, on_start=start, on_scheduled_wake=frame}

main :: proc() {
	app: App
	ui.run(&app, program, title="Meter")
}
