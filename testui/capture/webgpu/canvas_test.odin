#+build !js
package capture_webgpu

import "core:testing"
import alicorn "alicorn:runtime"
import renderer "alicorn:renderer/webgpu"
import "alicorn:testui"
import "alicorn:testui/capture"
import ui "alicorn:ui"

Graph :: struct {
	head: ui.Node_ID,
}

// The marker and the selection overlap. Their center pixel distinguishes
// description order from the direct surface's rectangles-first convention.
draw_graph :: proc(app: ^Graph, ctx: ^ui.UI) {
	if c := ui.canvas(ctx, "equalizer", width=200, height=100); c.open {
		ui.rectangle(&c, {0, 0, 1, 1}, {0, 0, 0, 1})
		points := [?]ui.Canvas_Point{{0, 0.7}, {0.3, 0.2}, {0.5, 0.5}, {1, 0.6}}
		ui.polyline(&c, points[:], {1, 1, 1, 1}, 2)
		ui.circle(&c, points[2], 10, {1, 0, 0, 1})
		ui.rectangle(&c, {0.48, 0.46, 0.04, 0.08}, {0, 1, 0, 1})
	}
	app.head = ui.geometry_surface(ctx, "cursor", width=200, height=20)
}

@(test)
test_canvas_order_and_recreated_device :: proc(t: ^testing.T) {
	for scale in ([4]f32{1, 1.25, 1.5, 2}) {
		app: Graph
		h, status := testui.open(&app, alicorn.Program(Graph){render=draw_graph}, width=200, height=120, scale=scale)
		defer testui.close(&h)
		if !testing.expect_value(t, status, testui.Status.Ok) { return }
		use()
		defer capture.set_renderer(nil)
		a, problem := capture.draw(&h)
		defer capture.image_destroy(&a)
		if !testing.expect(t, problem == "", problem) { return }
		b, again := capture.draw(&h) // capture creates a new device for each draw
		defer capture.image_destroy(&b)
		if !testing.expect(t, again == "", again) { return }
		testing.expect(t, string(a.pixels) == string(b.pixels))
		at := (int(50*scale)*a.width+int(100*scale))*4
		testing.expect(t, a.pixels[at+1] > 240 && a.pixels[at] < 10, "selection covers marker")
	}
}

@(test)
test_canvas_playback_uploads_only_cursor :: proc(t: ^testing.T) {
	app: Graph
	h, status := testui.open(&app, alicorn.Program(Graph){render=draw_graph}, width=200, height=120)
	defer testui.close(&h)
	if !testing.expect_value(t, status, testui.Status.Ok) { return }
	gpu: Device
	defer device_close(&gpu)
	if !testing.expect(t, device_open(&gpu)) { return }
	s, ok := renderer.Surface_Create(gpu.device, gpu.queue, .RGBA8Unorm)
	if !testing.expect(t, ok) { return }
	defer renderer.Surface_Destroy(&s)
	for i in 0..<65 {
		x := f32(i+1)
		head := [1]ui.Line_Segment{{{x, 0}, {x, 20}, 1, {1, 1, 1, 1}}}
		if !testing.expect(t, alicorn.gpu_surface_update_geometry(h.runtime, app.head, head[:], nil)) { return }
		display, valid := alicorn.paint_display_list(h.runtime)
		if !testing.expect(t, valid) { return }
		if !testing.expect_value(t, renderer.Surface_Prepare(&s, h.runtime, display, 200, 120, 1, 1), .Ok) { return }
		testing.expect_value(t, s.vertex_upload_count, u64(i+2))
		testing.expect_value(t, s.mesh_cache_hits, u64(i))
	}
}
