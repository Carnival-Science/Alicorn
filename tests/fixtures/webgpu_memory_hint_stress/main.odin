#+build !js

package webgpu_memory_hint_stress

// Issue #292: workloads that stress wgpu's allocator, to compare
// --wgpu-memory-preference=performance with =memory through the ordinary host.
// It redraws every frame and prints frame intervals for each phase.
//
//   --mode=textures  retain one 4096x4096 and three 2048x2048 images (112 MiB;
//                    the renderer caps images at 128), release them, then
//                    create and release mixed sizes for --cycles
//   --mode=glyphs    new glyphs every frame at sizes that keep adding atlas pages
//   --mode=animate   1,024 moving images, moving text and one image upload per
//                    frame for --seconds
//   --mode=empty     a blank window that redraws for --seconds
//   --mode=static    256 unchanging boxes that redraw for --seconds
//   --mode=windows   the animate scene in two windows; the second one closes and
//                    opens again for --cycles
//
// docs/research/issue-292-wgpu-memory-hints/stress_hint.py drives it.

import "core:fmt"
import "core:mem"
import "core:os"
import "core:slice"
import "core:strconv"
import "core:strings"
import "core:time"
import alicorn "alicorn:runtime"
import ui "alicorn:ui"
import webgpu "alicorn:ui/webgpu"

Mode :: enum { Textures, Glyphs, Animate, Windows, Empty, Static }

LARGE_SIZES := [?]int{4096, 2048, 2048, 2048}
MOVING_IMAGES :: 1024
CHILD_FRAMES :: 90
CHURN_SIZES := [?]int{256, 512, 1024, 2048, 3000}
GLYPH_SIZES := [?]f32{48, 96, 144, 192, 240}
GLYPHS_PER_FRAME :: 6

Scene :: struct {
	images: [dynamic]alicorn.Image_Handle,
	upload: alicorn.Image_Handle,
	frame: int,
}

App :: struct {
	mode: Mode,
	cycles, seconds: int,
	scene, child_scene: Scene,
	child_open, child_failed: bool,
	child_cycles: int,
	runes: [dynamic]rune,
	glyph_text: string,
	glyph_size: f32,
	phase: string,
	phase_index, phase_frame, cycle: int,
	intervals: [dynamic]f32, // ms
	last_frame, started: time.Tick,
	failed, finished: bool,
}

make_image :: proc(app: ^App, rt: ^alicorn.Runtime, width, height: int, seed: int) -> alicorn.Image_Handle {
	pixels := make([]u8, width*height*4)
	mem.set(raw_data(pixels), u8(60+seed*37%180), len(pixels))
	decoded := alicorn.Image_Decoded{width=width, height=height, rgba8=pixels, allocator=context.allocator}
	handle, err := alicorn.image_adopt_decoded(rt, &decoded)
	if err != .None {
		alicorn.image_decoded_destroy(&decoded)
		fmt.eprintln("[hint-stress] image failed", err)
		app.failed = true
	}
	return handle
}

release_images :: proc(app: ^App, rt: ^alicorn.Runtime, images: ^[dynamic]alicorn.Image_Handle) {
	for handle in images { if !alicorn.image_release(rt, handle) { app.failed = true } }
	clear(images)
}

phase_begin :: proc(app: ^App, name: string) {
	phase_report(app)
	app.phase = name
	app.phase_index += 1
	app.phase_frame = 0
	fmt.printf("[hint-stress] begin phase=%s\n", name)
}

phase_report :: proc(app: ^App) {
	if app.phase == "" || len(app.intervals) == 0 { return }
	slice.sort(app.intervals[:])
	n := len(app.intervals)
	late := 0
	for value in app.intervals { if value > 25 { late += 1 } }
	fmt.printf("[hint-stress] end phase=%s frames=%d p50=%.2f p95=%.2f p99=%.2f max=%.2f over25=%d\n",
		app.phase, n, app.intervals[n/2], app.intervals[n*95/100], app.intervals[n*99/100], app.intervals[n-1], late)
	clear(&app.intervals)
}

finish :: proc(app: ^App, window: ui.Application_Context) {
	if app.finished { return }
	phase_report(app)
	app.finished = true
	pages := 0
	if rt := ui.runtime_of(window); rt != nil {
		pages = len(rt.text_engine.atlas.pages_alpha)+len(rt.text_engine.atlas.pages_color)
	}
	fmt.printf("[hint-stress] result=%s atlas_pages=%d child_cycles=%d\n",
		"FAIL" if app.failed || app.child_failed else "PASS", pages, app.child_cycles)
	ui.quit(window)
}

large_scene_render :: proc(app: ^App, ctx: ^ui.UI) {
	if alicorn.container_begin(ctx, .Container, label="large", key="large",
		style=ui.layout_style(.Row, width=-1, grow=1, gap=4, clip=true), color=alicorn.Color{0.02, 0.03, 0.05, 1}) == 0 { return }
	for handle, index in app.scene.images {
		ui.image(ctx, handle, key=ui.key_u64(u64(index)), style=ui.layout_style(width=110, height=f32(200+app.scene.frame%100)))
	}
	ui.text(ctx, fmt.tprintf("frame %d", app.scene.frame), key="frame", size=14, decorative=true)
	alicorn.container_end(ctx)
}

glyph_scene_render :: proc(app: ^App, ctx: ^ui.UI) {
	if alicorn.container_begin(ctx, .Container, label="glyphs", key="glyphs",
		style=ui.layout_style(.Column, width=-1, grow=1, clip=true), color=alicorn.Color{0.02, 0.03, 0.05, 1}) == 0 { return }
	ui.text(ctx, app.glyph_text, key="glyph-text", size=app.glyph_size,
		style=ui.layout_style(width=1180, height=700), decorative=true)
	alicorn.container_end(ctx)
}

moving_scene_render :: proc(scene: ^Scene, ctx: ^ui.UI) {
	if alicorn.container_begin(ctx, .Container, label="moving", key="moving",
		style=ui.layout_style(.Column, width=-1, grow=1, clip=true), color=alicorn.Color{0.02, 0.03, 0.05, 1}) == 0 { return }
	for row in 0..<16 {
		if alicorn.container_begin(ctx, .Container, label="row", key=ui.key_u64(u64(row)),
			style=ui.layout_style(.Row, width=-1, height=20, gap=f32((scene.frame+row*5)%8))) == 0 { return }
		for column in 0..<64 {
			index := row*64+column
			if index >= len(scene.images) { break }
			ui.image(ctx, scene.images[index], key=ui.key_u64(1000+u64(index)), style=ui.layout_style(width=16, height=16))
		}
		alicorn.container_end(ctx)
	}
	if u64(scene.upload) != 0 {
		ui.image(ctx, scene.upload, key="upload", style=ui.layout_style(width=64, height=64))
	}
	for line in 0..<12 {
		ui.text(ctx, fmt.tprintf("line %d frame %d the quick brown fox jumps over the lazy dog", line, scene.frame),
			key=ui.key_u64(5000+u64(line)), size=f32(11+line), decorative=true)
	}
	alicorn.container_end(ctx)
}

plain_scene_render :: proc(app: ^App, ctx: ^ui.UI, boxes: int) {
	// The background changes slightly, so that every frame is presented.
	if alicorn.container_begin(ctx, .Container, label="plain", key="plain",
		style=ui.layout_style(.Column, width=-1, grow=1, clip=true), color=alicorn.Color{0.02, 0.03, 0.05+f32(app.scene.frame%2)*0.01, 1}) == 0 { return }
	for index in 0..<boxes {
		if alicorn.container_begin(ctx, .Container, label="box", key=ui.key_u64(u64(index)),
			style=ui.layout_style(width=f32(100+index), height=2), color=alicorn.Color{0.3, 0.5, 0.7, 1}) == 0 { return }
		alicorn.container_end(ctx)
	}
	alicorn.container_end(ctx)
}

render :: proc(app: ^App, ctx: ^ui.UI) {
	switch app.mode {
	case .Textures: large_scene_render(app, ctx)
	case .Glyphs: glyph_scene_render(app, ctx)
	case .Animate, .Windows: moving_scene_render(&app.scene, ctx)
	case .Empty: plain_scene_render(app, ctx, 0)
	case .Static: plain_scene_render(app, ctx, 256)
	}
}

initialize :: proc(app: ^App, window: ui.Application_Context) {
	rt := ui.runtime_of(window)
	app.started = time.tick_now()
	if app.mode == .Animate || app.mode == .Windows { moving_scene_fill(app, rt, &app.scene) }
	phase_begin(app, "settle")
}

moving_scene_fill :: proc(app: ^App, rt: ^alicorn.Runtime, scene: ^Scene) {
	for index in 0..<MOVING_IMAGES { append(&scene.images, make_image(app, rt, 16, 16, index)) }
}

moving_scene_step :: proc(app: ^App, rt: ^alicorn.Runtime, scene: ^Scene) {
	scene.frame += 1
	if u64(scene.upload) != 0 && !alicorn.image_release(rt, scene.upload) { app.failed = true }
	scene.upload = make_image(app, rt, 256, 256, scene.frame)
}

after_frame :: proc(app: ^App, window: ui.Application_Context) {
	if app.finished { return }
	now := time.tick_now()
	if app.phase_frame > 0 {
		append(&app.intervals, f32(time.duration_milliseconds(time.tick_diff(app.last_frame, now))))
	}
	app.last_frame = now
	app.phase_frame += 1
	next_frame(app, window)
}

// The scene changes here, between frames. Adopting an image in after_frame
// would describe several times before one present.
scheduled_wake :: proc(app: ^App, window: ui.Application_Context, _: ui.Scheduled_Wake_Class) {
	if app.finished { return }
	rt := ui.runtime_of(window)
	switch app.mode {
	case .Textures: step_textures(app, window, rt)
	case .Glyphs: step_glyphs(app, window)
	case .Animate:
		moving_scene_step(app, rt, &app.scene)
		if app.phase == "settle" && app.phase_frame > 300 { phase_begin(app, "animate") }
		if int(time.duration_seconds(time.tick_since(app.started))) >= app.seconds { finish(app, window); return }
	case .Empty, .Static:
		app.scene.frame += 1
		if app.phase == "settle" && app.phase_frame > 300 { phase_begin(app, "plain") }
		if int(time.duration_seconds(time.tick_since(app.started))) >= app.seconds { finish(app, window); return }
	case .Windows: step_windows(app, window, rt)
	}
	if app.failed || app.child_failed { finish(app, window); return }
	alicorn.invalidate_root(rt, "hint stress frame")
}

next_frame :: proc(app: ^App, window: ui.Application_Context) {
	if !ui.schedule_after(window, .Frequent, 1) { app.failed = true }
}

step_textures :: proc(app: ^App, window: ui.Application_Context, rt: ^alicorn.Runtime) {
	scene := &app.scene
	scene.frame += 1
	switch app.phase {
	case "settle":
		if app.phase_frame > 300 { phase_begin(app, "retain") }
	case "retain":
		if app.phase_frame%8 == 0 && len(scene.images) < len(LARGE_SIZES) {
			size := LARGE_SIZES[len(scene.images)]
			append(&scene.images, make_image(app, rt, size, size, app.phase_frame))
		}
		if len(scene.images) == len(LARGE_SIZES) { phase_begin(app, "retained") }
	case "retained":
		if app.phase_frame > 500 {
			release_images(app, rt, &scene.images)
			phase_begin(app, "released")
		}
	case "released":
		if app.phase_frame > 500 { phase_begin(app, "churn") }
	case "churn":
		if app.phase_frame%4 == 1 {
			release_images(app, rt, &scene.images)
			if app.cycle >= app.cycles { phase_begin(app, "after"); return }
			app.cycle += 1
			for size, index in CHURN_SIZES { append(&scene.images, make_image(app, rt, size, size-app.cycle%7, app.cycle+index)) }
		}
	case "after":
		if app.phase_frame > 500 { finish(app, window) }
	}
}

step_glyphs :: proc(app: ^App, window: ui.Application_Context) {
	if app.phase == "settle" {
		if app.phase_frame > 300 { phase_begin(app, "grow") }
		return
	}
	if app.phase == "after" {
		if app.phase_frame > 500 { finish(app, window) }
		return
	}
	step := app.phase_frame-1
	per_size := (len(app.runes)+GLYPHS_PER_FRAME-1)/GLYPHS_PER_FRAME
	if step >= per_size*len(GLYPH_SIZES) { phase_begin(app, "after"); return }
	start := step%per_size*GLYPHS_PER_FRAME
	end := min(start+GLYPHS_PER_FRAME, len(app.runes))
	builder := strings.builder_make(context.temp_allocator)
	for value in app.runes[start:end] { strings.write_rune(&builder, value) }
	delete(app.glyph_text)
	app.glyph_text = strings.clone(strings.to_string(builder))
	app.glyph_size = GLYPH_SIZES[step/per_size]
}

step_windows :: proc(app: ^App, window: ui.Application_Context, rt: ^alicorn.Runtime) {
	moving_scene_step(app, rt, &app.scene)
	if app.phase == "settle" {
		if app.phase_frame > 300 { phase_begin(app, "cycle") }
		return
	}
	if app.phase == "after" {
		if app.phase_frame > 500 { finish(app, window) }
		return
	}
	if app.child_open { return }
	if app.child_cycles >= app.cycles { phase_begin(app, "after"); return }
	app.child_cycles += 1
	app.child_open = true
	if !ui.open_window(window, app, ui.Program(App){
		render=proc(app: ^App, ctx: ^ui.UI) { moving_scene_render(&app.child_scene, ctx) },
		on_initialize=proc(app: ^App, window: ui.Application_Context) {
			app.child_scene.frame = 0
			moving_scene_fill(app, ui.runtime_of(window), &app.child_scene)
		},
		on_after_frame=next_frame,
		on_scheduled_wake=proc(app: ^App, window: ui.Application_Context, _: ui.Scheduled_Wake_Class) {
			rt := ui.runtime_of(window)
			moving_scene_step(app, rt, &app.child_scene)
			if app.child_scene.frame == CHILD_FRAMES { ui.quit(window) }
			alicorn.invalidate_root(rt, "hint stress child frame")
		},
		on_stop=proc(app: ^App) {
			// The child runtime owns its images and is going away with them.
			clear(&app.child_scene.images)
			app.child_scene.upload = {}
			app.child_open = false
		},
		on_open_failed=proc(app: ^App) { app.child_failed = true; app.child_open = false },
	}, title="Alicorn hint stress child", width=1000, height=700) {
		app.child_failed = true
	}
}

argument_int :: proc(prefix: string, default_value: int) -> int {
	for argument in os.args {
		if !strings.has_prefix(argument, prefix) { continue }
		if value, ok := strconv.parse_int(strings.trim_prefix(argument, prefix)); ok { return value }
	}
	return default_value
}

main :: proc() {
	app := new(App)
	app.cycles = argument_int("--cycles=", 60)
	app.seconds = argument_int("--seconds=", 60)
	for argument in os.args {
		switch argument {
		case "--mode=textures": app.mode = .Textures
		case "--mode=glyphs": app.mode = .Glyphs
		case "--mode=animate": app.mode = .Animate
		case "--mode=windows": app.mode = .Windows
		case "--mode=empty": app.mode = .Empty
		case "--mode=static": app.mode = .Static
		}
	}
	for value in rune(33)..=rune(126) { append(&app.runes, value) }
	for value in rune(161)..=rune(383) { append(&app.runes, value) }
	for value in rune(0x391)..=rune(0x3c9) { if value != 0x3a2 { append(&app.runes, value) } }
	for value in rune(0x410)..=rune(0x44f) { append(&app.runes, value) }
	webgpu.run(app, ui.Program(App){render=render, on_initialize=initialize, on_after_frame=after_frame, on_scheduled_wake=scheduled_wake},
		title="Alicorn hint stress", width=1200, height=760)
	if !app.finished { fmt.println("[hint-stress] result=FAIL host stopped early") }
	os.exit(1 if app.failed || app.child_failed || !app.finished else 0)
}
