// The shapes #247 names, drawn with ui.canvas and nothing else. Capture it with
//   -define:ALICORN_CAPTURE=true ... --capture out/shapes --size 760x300 --scale 2
package main

import "core:fmt"
import "core:math"
import "core:time"
import alicorn "alicorn:runtime"
import "alicorn:testui/capture"
import ui "alicorn:ui"

App :: struct {}

INK, QUIET, WAVE, PLAY, WELL :: ui.Color{0.93, 0.92, 0.9, 1}, ui.Color{0.45, 0.47, 0.49, 1}, ui.Color{0.62, 1, 0.75, 1}, ui.Color{1, 0.42, 0.17, 1}, ui.Color{0.05, 0.05, 0.055, 1}

Shape :: #type proc(c: ^ui.Canvas)
Sample :: struct { name: string, draw: Shape }

SAMPLES := [?]Sample{
	{"Gain", gain}, {"Playback", playback}, {"Meter", meter}, {"Selection", selection},
	{"Transport", transport}, {"Region", region}, {"Drag preview", drag_preview},
}

// The two helpers the canvas lacked. It has ui.arc now, in radians from the right;
// this trial is kept as it was. Angles are turns, clockwise from the top.
arc :: proc(c: ^ui.Canvas, center: ui.Canvas_Point, radius, from, to: f32, color: ui.Color, thickness: f32) {
	points: [49]ui.Canvas_Point
	for &p, i in points {
		angle := (from+(to-from)*f32(i)/48-0.25)*math.TAU
		p = {center.x+math.cos(angle)*radius, center.y+math.sin(angle)*radius}
	}
	ui.polyline(c, points[:], color, thickness)
}

// fill covers a convex outline with rows half a unit high.
fill :: proc(c: ^ui.Canvas, outline: []ui.Canvas_Point, color: ui.Color) {
	top, bottom := outline[0].y, outline[0].y
	for p in outline { top, bottom = min(top, p.y), max(bottom, p.y) }
	for y := top; y < bottom; y += 0.5 {
		left, right := f32(1e9), f32(-1e9)
		for p, i in outline {
			q := outline[(i+1)%len(outline)]
			if (p.y <= y+0.25) == (q.y <= y+0.25) { continue }
			x := p.x+(q.x-p.x)*(y+0.25-p.y)/(q.y-p.y)
			left, right = min(left, x), max(right, x)
		}
		if right > left { ui.rectangle(c, {left, y, right-left, 0.5}, color) }
	}
}

gain :: proc(c: ^ui.Canvas) {
	center, value := ui.Canvas_Point{50, 50}, f32(0.68)
	arc(c, center, 34, -0.375, 0.375, QUIET, 5)
	arc(c, center, 34, -0.375, -0.375+0.75*value, PLAY, 5)
	ui.circle(c, center, 25, {0.16, 0.17, 0.18, 1})
	angle := (-0.375+0.75*value-0.25)*math.TAU
	ui.line(c, {50+math.cos(angle)*10, 50+math.sin(angle)*10}, {50+math.cos(angle)*22, 50+math.sin(angle)*22}, INK, 3)
}

playback :: proc(c: ^ui.Canvas) {
	arc(c, {50, 50}, 32, 0, 1, QUIET, 3)
	arc(c, {50, 50}, 32, 0, 0.37, PLAY, 4)
	fill(c, []ui.Canvas_Point{{43, 38}, {62, 50}, {43, 62}}, INK)
}

meter :: proc(c: ^ui.Canvas) {
	for level, channel in ([2]int{13, 11}) {
		for step in 0..<16 {
			color := PLAY if step >= 13 else WAVE
			if step >= level { color.a = 0.16 }
			ui.rectangle(c, {36+f32(channel)*16, 88-f32(step)*5, 12, 4}, color)
		}
	}
}

selection :: proc(c: ^ui.Canvas) {
	ui.rectangle(c, {4, 20, 92, 60}, WELL)
	ui.rectangle(c, {26, 20, 44, 60}, {1, 0.42, 0.17, 0.2})
	for x, side in ([2]f32{26, 70}) {
		way := f32(1 if side == 0 else -1)
		ui.line(c, {x, 20}, {x, 80}, PLAY, 2)
		fill(c, []ui.Canvas_Point{{x, 20}, {x+way*10, 20}, {x, 32}}, PLAY)
		fill(c, []ui.Canvas_Point{{x, 80}, {x+way*10, 80}, {x, 68}}, PLAY)
	}
}

transport :: proc(c: ^ui.Canvas) {
	fill(c, []ui.Canvas_Point{{4, 36}, {36, 36}, {30, 64}, {4, 64}}, ui.Color{0.16, 0.17, 0.18, 1})
	fill(c, []ui.Canvas_Point{{38, 36}, {70, 36}, {64, 64}, {32, 64}}, PLAY)
	fill(c, []ui.Canvas_Point{{72, 36}, {96, 36}, {96, 64}, {66, 64}}, ui.Color{0.16, 0.17, 0.18, 1})
	fill(c, []ui.Canvas_Point{{46, 43}, {58, 50}, {46, 57}}, WELL)
	ui.rectangle(c, {14, 45, 10, 10}, INK)
	fill(c, []ui.Canvas_Point{{78, 44}, {86, 50}, {78, 56}}, INK)
	ui.rectangle(c, {86, 44, 3, 12}, INK)
}

// A region of the map in the shape of what is in it. ui.polygon is convex, so answers for the pointer.
REGION := [?]ui.Canvas_Point{{20, 30}, {52, 14}, {84, 34}, {78, 70}, {44, 86}, {16, 62}}

region :: proc(c: ^ui.Canvas) {
	fill(c, REGION[:], {0.62, 1, 0.75, 0.12})
	ui.polyline(c, REGION[:], WAVE, 1.5)
	ui.line(c, REGION[len(REGION)-1], REGION[0], WAVE, 1.5)
	for p in ([4]ui.Canvas_Point{{40, 38}, {58, 50}, {46, 66}, {66, 36}}) { ui.circle(c, p, 3, WAVE) }
}

hit_region :: proc(at: ui.Canvas_Point) -> bool {
	for p, i in REGION {
		q := REGION[(i+1)%len(REGION)]
		if (q.x-p.x)*(at.y-p.y)-(q.y-p.y)*(at.x-p.x) < 0 { return false }
	}
	return true
}

drag_preview :: proc(c: ^ui.Canvas) {
	ui.rectangle(c, {8, 34, 84, 32}, {0.16, 0.17, 0.18, 1})
	ui.rectangle(c, {8, 34, 3, 32}, PLAY)
	for i in 0..<20 { half := 12*math.exp(-f32(i)*0.13); ui.line(c, {18+f32(i)*3.5, 50-half}, {18+f32(i)*3.5, 50+half}, WAVE, 2) }
}

render :: proc(app: ^App, ctx: ^ui.UI) {
	if ui.row(ctx, key="shapes", padding=12, gap=8) {
		for sample in SAMPLES {
			if ui.column(ctx, key=sample.name, width=100, gap=6) {
				if c := ui.canvas(ctx, "shape", width=100, height=100); c.open {
					ui.canvas_transform_push(&c, {0, 0}, {0.01, 0.01})
					sample.draw(&c)
					ui.canvas_transform_pop(&c)
				}
				_ = ui.text(ctx, sample.name, size=12)
			}
		}
	}
}

// One frame of forty gain knobs that all move, on one canvas each, against the
// arc surfaces the Gallery's knobs are made of.
measure :: proc() {
	FRAMES :: 600
	for surfaces in ([2]bool{false, true}) {
		rt := alicorn.new_runtime({0, 0, 1200, 600})
		defer alicorn.destroy_runtime(&rt)
		total: time.Duration
		for frame in 0..<FRAMES {
			defer free_all(context.temp_allocator)
			start := time.tick_now()
			alicorn.invalidate_root(&rt, "measure")
			ctx, _ := alicorn.begin_frame(&rt)
			alicorn.container_begin(&ctx, .Root, key="root", style=alicorn.layout_style(.Column))
			value := f32(frame%100)/100
			for knob in 0..<40 {
				if !surfaces {
					if c := ui.canvas(&ctx, fmt.tprint(knob), width=100, height=12); c.open {
						arc(&c, {0.5, 0.5}, 0.34, -0.375, 0.375, QUIET, 5)
						arc(&c, {0.5, 0.5}, 0.34, -0.375, -0.375+0.75*max(value, 0.01), PLAY, 5)
					}
					continue
				}
				owner := alicorn.container_begin(&ctx, .Container, key=alicorn.key_u64(u64(knob)), style=alicorn.layout_style(width=100, height=12))
				_ = owner
				for sweep, i in ([2]f32{0.75, 0.75*max(value, 0.01)}) {
					id := alicorn.surface_begin(&ctx, alicorn.Style_Color_Role.Accent, key=alicorn.key_u64(u64(i)), style=alicorn.layout_style(width=12, height=12),
						shape=alicorn.surface_shape_arc(0.75*math.PI, sweep*math.TAU, radius=0.42), fill=ui.Color{}, stroke=alicorn.Paint_Stroke{color=PLAY, width=1})
					if id != 0 { alicorn.surface_end(&ctx); _ = alicorn.position_child(&ctx, id, alicorn.positioned(0, 0)) }
				}
				alicorn.container_end(&ctx)
			}
			alicorn.container_end(&ctx)
			alicorn.end_frame(&ctx)
			if frame >= 100 { total += time.tick_since(start) }
			alicorn.gpu_surface_frame_consumed(&rt)
			alicorn.presentation_frame_consumed(&rt)
			if frame == FRAMES-1 {
				fmt.printfln("%s: %v per frame, %d nodes, %s", "arc surfaces" if surfaces else "canvas arcs ", total/(FRAMES-100), len(rt.nodes), rt.diagnostic)
			}
		}
	}
}

main :: proc() {
	app: App
	if capture.command_line(&app, alicorn.Program(App){render=render}, 780, 150) { return }
	assert(hit_region({50, 50}) && !hit_region({18, 20}))
	measure()
}
