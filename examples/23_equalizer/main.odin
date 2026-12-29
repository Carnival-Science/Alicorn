package main

// 23 · Equalizer draws a frequency response with ui.canvas (experimental).
//
// The curve, grid and markers are described from the same gains the sliders
// change. Nothing here keeps geometry, compares old values or asks for a redraw.

import "core:fmt"
import "core:math"
import ui "alicorn:ui"

MAX_DB :: 18
CURVE_POINTS :: 128
MIN_HZ, MAX_HZ :: f32(20), f32(20_000)

Band :: struct { name: string, hz, gain: f32 }

App :: struct {
	bands:  [4]Band,
	bypass: bool,
	detail: bool, // show 200 Hz to 5 kHz only
}

app_make :: proc() -> App {
	return {bands={{"Low", 80, 4}, {"Low mid", 400, -3}, {"High mid", 2500, 2}, {"High", 9000, 6}}}
}

render :: proc(app: ^App, ctx: ^ui.UI) {
	if ui.column(ctx, grow=1, padding=20, gap=12) {
		ui.text(ctx, "23 · Equalizer", size=24)
		response(app, ctx)
		for &band in app.bands {
			if ui.row(ctx, key=band.name, height=30, gap=12, align=.Center) {
				ui.text(ctx, band.name, width=80)
				_ = ui.slider_f32(ctx, band.name, &band.gain, -MAX_DB, MAX_DB, step=0.5, grow=1)
				ui.text(ctx, fmt.tprintf("%+.1f dB", band.gain), width=80)
			}
		}
		if ui.row(ctx, height=30, gap=20, align=.Center) {
			_ = ui.checkbox(ctx, "Bypass", &app.bypass, width=100)
			_ = ui.checkbox(ctx, "Show mids", &app.detail, width=120)
		}
	}
}

response :: proc(app: ^App, ctx: ^ui.UI) {
	line := ui.style_color(ctx, .Muted_Text if app.bypass else .Accent)
	grid := ui.style_color(ctx, .Border)
	if c := ui.canvas(ctx, "response", height=220); c.open {
		ui.rectangle(&c, {0, 0, 1, 1}, ui.style_color(ctx, .Surface))
		// The margin keeps the markers inside at every window size.
		ui.canvas_inset_push(&c, 10, 10)
		ui.canvas_clip_push(&c, {0, 0, 1, 1})
		if app.detail {
			left, right := hz_to_x(200), hz_to_x(5000)
			ui.canvas_transform_push(&c, {-left/(right-left), 0}, {1/(right-left), 1})
		} else {
			ui.canvas_transform_push(&c, {0, 0}, {1, 1})
		}
		for hz in ([?]f32{20, 50, 100, 200, 500, 1000, 2000, 5000, 10_000, 20_000}) {
			ui.line(&c, {hz_to_x(hz), 0}, {hz_to_x(hz), 1}, grid)
		}
		for db := f32(-12); db <= 12; db += 6 { ui.line(&c, {0, db_to_y(db)}, {1, db_to_y(db)}, grid) }

		points: [CURVE_POINTS]ui.Canvas_Point
		for &point, i in points {
			x := f32(i)/(CURVE_POINTS-1)
			point = {x, db_to_y(gain_at(app, x))}
		}
		ui.polyline(&c, points[:], line, 2)
		for band in app.bands {
			x := hz_to_x(band.hz)
			ui.circle(&c, {x, db_to_y(gain_at(app, x))}, 5, line)
		}
		ui.canvas_transform_pop(&c)
		ui.canvas_clip_pop(&c)
		ui.canvas_inset_pop(&c)
	}
}

hz_to_x :: proc(hz: f32) -> f32 { return math.log10(hz/MIN_HZ)/math.log10(MAX_HZ/MIN_HZ) }
db_to_y :: proc(db: f32) -> f32 { return 0.5-clamp(db, -MAX_DB, MAX_DB)/(2*MAX_DB) }

// A bell per band on the logarithmic axis: a drawing, not a filter design.
gain_at :: proc(app: ^App, x: f32) -> (gain: f32) {
	if app.bypass { return 0 }
	for band in app.bands {
		d := (x-hz_to_x(band.hz))/0.09
		gain += band.gain*math.exp(-0.5*d*d)
	}
	return
}

main :: proc() {
	app := app_make()
	ui.run(&app, render, title="Alicorn · Equalizer", width=640, height=520)
}
