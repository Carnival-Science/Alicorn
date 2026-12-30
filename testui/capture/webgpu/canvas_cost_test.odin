#+build !js
package capture_webgpu

import "core:fmt"
import "core:math"
import "core:testing"
import "core:time"
import alicorn "alicorn:runtime"
import renderer "alicorn:renderer/webgpu"
import cpu "alicorn:renderer/cpu"
import "alicorn:testui"
import scenes "alicorn:tests/fixtures/canvas_quality"
import ui "alicorn:ui"
import "vendor:wgpu"

// -define:CANVAS_COSTS=true prints what drawings cost on this machine.
CANVAS_COSTS :: #config(CANVAS_COSTS, false)

// A wave, a cloud of points and what moves over them, each on its own canvas.
Deck :: struct {
	peaks:    [][2]i16,
	head:     f32, // the playhead
	selected: int,
}

deck_point :: proc(i: int) -> ui.Canvas_Point { return {f32((i*73)%397)/397, f32((i*41)%199)/199} }

draw_deck :: proc(app: ^Deck, ctx: ^ui.UI) {
	if ui.column(ctx, padding=0, gap=0) {
		if c := ui.canvas(ctx, "wave", width=400, height=60); c.open { ui.canvas_waveform(&c, app.peaks, 0, 1, {1, 1, 1, 1}) }
		if c := ui.canvas(ctx, "points", width=400, height=200); c.open {
			for i in 0..<1000 { ui.circle(&c, deck_point(i), 2.5, {0.4, 0.9, 0.6, 1}) }
		}
		if c := ui.canvas(ctx, "head", width=400, height=60); c.open {
			_ = alicorn.position_child(ctx, c.node, alicorn.positioned(0, 0))
			ui.line(&c, {app.head, 0}, {app.head, 1}, {1, 0.4, 0.2, 1}, 1)
		}
		if c := ui.canvas(ctx, "selection", width=400, height=200); c.open {
			_ = alicorn.position_child(ctx, c.node, alicorn.positioned(0, 60))
			ui.ring(&c, deck_point(app.selected), 9, {1, 1, 1, 1}, 2)
			ui.ring(&c, deck_point(app.selected+1), 9, {1, 0.4, 0.2, 1}, 2)
			ui.line(&c, deck_point(app.selected), deck_point(app.selected+1), {1, 1, 1, 1}, 1.5)
		}
	}
}

@(test)
test_only_what_moves_is_uploaded :: proc(t: ^testing.T) {
	peaks: [4000][2]i16
	for &p, i in peaks { v := i16(20000*math.sin(f32(i)*0.7)*math.exp(-f32(i)/2000)); p = {-abs(v), abs(v)} }
	app := Deck{peaks=peaks[:]}
	h, status := testui.open(&app, alicorn.Program(Deck){render=draw_deck}, width=400, height=260)
	defer testui.close(&h)
	if !testing.expect(t, status == .Ok, testui.hard_error_text(&h)) { return }
	gpu: Device
	defer device_close(&gpu)
	if !testing.expect(t, device_open(&gpu)) { return }
	s, ok := renderer.Surface_Create(gpu.device, gpu.queue, .RGBA8Unorm)
	if !testing.expect(t, ok) { return }
	defer renderer.Surface_Destroy(&s)
	prepare :: proc(t: ^testing.T, h: ^testui.Test_Handle(Deck), s: ^renderer.Surface_Renderer) -> (count, bytes: u64) {
		count, bytes = s.vertex_upload_count, s.vertex_upload_bytes
		display, valid := alicorn.paint_display_list(h.runtime)
		testing.expect(t, valid)
		testing.expect_value(t, renderer.Surface_Prepare(s, h.runtime, display, 400, 260, 1, 1), .Ok)
		return s.vertex_upload_count-count, s.vertex_upload_bytes-bytes
	}
	count, all := prepare(t, &h, &s)
	testing.expect_value(t, count, 4)
	for i in 0..<20 {
		app.head += 0.0213
		_ = testui.refresh(&h)
		count, bytes := prepare(t, &h, &s)
		testing.expectf(t, count == 1 && bytes < 2000, "a moving playhead uploads %v drawings, %v bytes", count, bytes)
	}
	for i in 0..<20 {
		app.selected += 3
		_ = testui.refresh(&h)
		count, bytes := prepare(t, &h, &s)
		testing.expectf(t, count == 1 && bytes < all/10, "a moving selection uploads %v drawings, %v of %v bytes", count, bytes, all)
	}
	// Described again but the same, and then left alone.
	_ = testui.refresh(&h)
	count, _ = prepare(t, &h, &s)
	testing.expect_value(t, count, 0)
	for _ in 0..<30 {
		_ = testui.advance_time(&h, 16*time.Millisecond)
		count, _ = prepare(t, &h, &s)
		testing.expect_value(t, count, 0)
	}
	// What a host does once it has drawn.
	alicorn.frame_submission_succeeded(h.runtime)
	alicorn.presentation_frame_consumed(h.runtime)
	alicorn.gpu_surface_frame_consumed(h.runtime)
	testing.expect(t, !alicorn.frame_needs_submission(h.runtime) && !alicorn.presentation_needs_frame(h.runtime) && !h.runtime.invalidated,
		"a drawing that rests asks for nothing")
}

when CANVAS_COSTS {

Costly :: struct { scene: scenes.Scene, copies: int, nudge: f32 }

draw_costly :: proc(app: ^Costly, ctx: ^ui.UI) {
	if ui.column(ctx, padding=0, gap=0) {
		for i in 0..<app.copies {
			c := ui.canvas(ctx, fmt.tprint("copy", i), width=app.scene.size.x, height=app.scene.size.y)
			_ = alicorn.position_child(ctx, c.node, alicorn.positioned(f32(i%4)*130, f32(i/4)*30))
			if c.open {
				ui.canvas_inset_push(&c, app.nudge, 0) // changes, so that everything is built again
				scenes.describe(&app.scene, &c)
				ui.canvas_inset_pop(&c)
			}
		}
	}
}

@(test)
test_print_what_drawings_cost :: proc(t: ^testing.T) {
	gpu: Device
	defer device_close(&gpu)
	if !testing.expect(t, device_open(&gpu)) { return }
	WIDTH, HEIGHT :: 3840, 600
	FORMAT :: wgpu.TextureFormat.RGBA8Unorm
	texture := wgpu.DeviceCreateTexture(gpu.device, &wgpu.TextureDescriptor{
		usage={.RenderAttachment, .CopySrc}, dimension=._2D, size={width=WIDTH, height=HEIGHT, depthOrArrayLayers=1},
		format=FORMAT, mipLevelCount=1, sampleCount=1,
	})
	defer wgpu.TextureRelease(texture)
	view := wgpu.TextureCreateView(texture)
	defer wgpu.TextureViewRelease(view)

	around :: scenes.around
	markers :: proc(count: int) -> scenes.Scene {
		shapes := make([]scenes.Shape, count, context.temp_allocator)
		for &s, i in shapes { s = scenes.around(.Disc, {f32((i*73)%997)+1, f32((i*41)%599)+1}, 2.5, 0) }
		return {size={1000, 600}, shapes=shapes}
	}
	rings := make([]scenes.Shape, 2, context.temp_allocator)
	rings[0], rings[1] = around(.Ring, {30, 30}, 18, 2.5), around(.Ring, {70, 70}, 18, 2.5)
	thumbnail, wide := scenes.make_scene(.Bars), scenes.make_scene(.Dense)
	thumbnail.size, thumbnail.waves[0].bounds = {120, 24}, {0, 0, 120, 24}
	wide.size, wide.waves[0].bounds = {3840, 200}, {0, 0, 3840, 200}
	empty: f64
	for c in ([?]struct{ name: string, scene: scenes.Scene, copies: int }{
		{"nothing", {size={10, 10}}, 1}, {"two rings", {size={100, 100}, shapes=rings}, 1},
		{"200 markers", markers(200), 1}, {"1,000 markers", markers(1000), 1}, {"10,000 markers", markers(10_000), 1},
		{"40 thumbnails", thumbnail, 40}, {"a waveform 3,840 wide", wide, 1},
	}) {
		app := Costly{scene=c.scene, copies=c.copies}
		h, status := testui.open(&app, alicorn.Program(Costly){render=draw_costly}, width=WIDTH, height=HEIGHT)
		defer testui.close(&h)
		if !testing.expect_value(t, status, testui.Status.Ok) { return }
		compositor, created := renderer.Compositor_Create(gpu.device, gpu.queue, FORMAT)
		if !testing.expect(t, created) { return }
		defer renderer.Compositor_Destroy(&compositor)
		ROUNDS :: 40
		build, prepare, drawn: [ROUNDS]f64
		for i in 0..<ROUNDS {
			app.nudge = 0.001*f32(i%2+1)
			started := time.tick_now()
			_ = testui.refresh(&h)
			build[i] = time.duration_microseconds(time.tick_since(started))
			display, _ := alicorn.paint_display_list(h.runtime)
			started = time.tick_now()
			if !testing.expect_value(t, renderer.Compositor_Prepare(&compositor, h.runtime, display, WIDTH, HEIGHT, 1, 1), .Ok) { return }
			prepare[i] = time.duration_microseconds(time.tick_since(started))
			_ = wgpu.DevicePoll(gpu.device, true)
			encoder := wgpu.DeviceCreateCommandEncoder(gpu.device)
			defer wgpu.CommandEncoderRelease(encoder)
			PASSES :: 20 // enough that waiting is not what is measured
			for _ in 0..<PASSES {
				if !testing.expect_value(t, renderer.Compositor_Encode(&compositor, h.runtime, display, view, WIDTH, HEIGHT, 1, 1, encoder, true, CLEAR), .Ok) { return }
			}
			command := wgpu.CommandEncoderFinish(encoder)
			defer wgpu.CommandBufferRelease(command)
			started = time.tick_now()
			wgpu.QueueSubmit(gpu.queue, {command})
			serial := renderer.Compositor_Commit_Submission(&compositor, h.runtime)
			_ = wgpu.DevicePoll(gpu.device, true)
			drawn[i] = time.duration_microseconds(time.tick_since(started))/PASSES
			if serial != 0 { _ = renderer.Compositor_Complete_Submission(&compositor, serial) }
		}
		display, _ := alicorn.paint_display_list(h.runtime)
		vertices := 0
		for command in display.commands {
			if !alicorn.paint_command_is_geometry(command) { continue }
			payload, _ := alicorn.gpu_surface_payload_resolve(h.runtime, command.payload.(alicorn.Geometry_Paint).geometry)
			vertices += cpu.GPU_Surface_Vertex_Count(payload)
		}
		least :: proc(all: []f64) -> f64 { m := all[4]; for v in all[4:] { m = min(m, v) }; return m }
		if empty == 0 { empty = least(drawn[:]) }
		fmt.printfln("cost: %-24s %7v vertices %8.1f KB  describe and build %8.1f us  upload %7.1f us  gpu %7.1f us", c.name, vertices,
			f64(vertices*size_of(cpu.Vertex))/1024, least(build[:]), least(prepare[:]), least(drawn[:])-empty)
	}
}

}
