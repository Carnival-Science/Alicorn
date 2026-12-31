#+build !js
package capture_webgpu

import "core:fmt"
import "core:testing"
import "core:time"
import alicorn "alicorn:runtime"
import renderer "alicorn:renderer/webgpu"
import "alicorn:testui"
import "alicorn:testui/capture"
import ui "alicorn:ui"

PART_WIDTH :: 300
PART_HEIGHT :: 200

// A cloud of points that goes from one projection to another, and a few of them in
// other shapes. at_once puts each where it is said to be seen.
Cloud :: struct {
	projection, count: int,
	at_once: bool,
	seen: []([2]f32),
	node: ui.Node_ID,
}

cloud_place :: proc(projection, i: int) -> [2]f32 {
	if projection == 0 { return {20+f32((i*73)%259), 20+f32((i*41)%157)} }
	return {20+f32((i*31)%251), 20+f32((i*67)%149)}
}

draw_cloud :: proc(app: ^Cloud, ctx: ^ui.UI) {
	if ui.panel(ctx, key="page", width=PART_WIDTH, height=PART_HEIGHT, fill=ui.Color{0.1, 0.1, 0.12, 1}) {
		if c := ui.canvas(ctx, "cloud", width=PART_WIDTH, height=PART_HEIGHT); c.open {
			app.node = c.node
			ui.canvas_transform_push(&c, {0, 0}, {1.0/PART_WIDTH, 1.0/PART_HEIGHT})
			ui.line(&c, {0, 100}, {PART_WIDTH, 100}, {0.3, 0.3, 0.4, 1}, 1) // it stays
			for i in 0..<app.count {
				p := app.seen[i] if app.at_once else cloud_place(app.projection, i)
				at := ui.Canvas_Point{p.x, p.y}
				if !app.at_once { ui.canvas_part_push(&c, ui.Canvas_Part_ID(i+1), at) }
				switch i%50 {
				case 7: ui.ring(&c, at, 9, {1, 0.5, 0.2, 1}, 2)
				case 9: ui.circle(&c, at, 8, {0.3, 0.6, 1, 1})
				case: ui.circle(&c, at, 2.5, {0.5, 0.9, 0.6, 1})
				}
				if !app.at_once { ui.canvas_part_pop(&c) }
			}
			ui.canvas_transform_pop(&c)
		}
	}
}

// Halfway, a drawing whose parts are moved by the graphics card looks like one that
// was described with them there.
@(test)
test_moving_parts_look_like_parts_described_there :: proc(t: ^testing.T) {
	COUNT :: 120
	for scale in ([?]f32{1, 1.5}) {
		app := Cloud{count=COUNT}
		h, status := testui.open(&app, alicorn.Program(Cloud){render=draw_cloud}, width=PART_WIDTH, height=PART_HEIGHT, scale=scale)
		defer testui.close(&h)
		if !testing.expect_value(t, status, testui.Status.Ok) { return }
		_ = testui.advance_time(&h, 16*time.Millisecond)
		app.projection = 1
		_ = testui.refresh(&h)
		for _ in 0..<5 { _ = testui.advance_time(&h, 16*time.Millisecond) }
		seen: [COUNT][2]f32
		for &p, i in seen {
			offset, moving := alicorn.canvas_part_offset(h.runtime, app.node, ui.Canvas_Part_ID(i+1))
			testing.expect(t, moving)
			p = cloud_place(1, i)+offset
		}
		for use in ([?]bool{false, true}) {
			app.at_once = false
			moved, first := picture(t, &h, use)
			defer capture.image_destroy(&moved)
			still := Cloud{count=COUNT, at_once=true, seen=seen[:]}
			other, opened := testui.open(&still, alicorn.Program(Cloud){render=draw_cloud}, width=PART_WIDTH, height=PART_HEIGHT, scale=scale)
			defer testui.close(&other)
			if !testing.expect_value(t, opened, testui.Status.Ok) { return }
			laid, second := picture(t, &other, use)
			defer capture.image_destroy(&laid)
			if !first || !second { return }
			count, worst := differing(moved, laid)
			if worst > 3 {
				capture_write(moved, fmt.tprintf("%s/parts-moved-%v-%v.png", CAPTURE_TEST_DIR, scale, use))
				capture_write(laid, fmt.tprintf("%s/parts-laid-%v-%v.png", CAPTURE_TEST_DIR, scale, use))
			}
			testing.expectf(t, worst <= 3, "%s at %v: %d pixels differ, by up to %d", moved.renderer, scale, count, worst)
		}
	}
}

// Thousands of marks go from one projection to the next with one description, one
// upload for the change, and none for the frames.
@(test)
test_moving_parts_are_uploaded_once :: proc(t: ^testing.T) {
	app := Cloud{count=5000}
	h, status := testui.open(&app, alicorn.Program(Cloud){render=draw_cloud}, width=PART_WIDTH, height=PART_HEIGHT)
	defer testui.close(&h)
	if !testing.expect_value(t, status, testui.Status.Ok) { return }
	gpu: Device
	defer device_close(&gpu)
	if !testing.expect(t, device_open(&gpu)) { return }
	s, ok := renderer.Surface_Create(gpu.device, gpu.queue, .RGBA8Unorm)
	if !testing.expect(t, ok) { return }
	defer renderer.Surface_Destroy(&s)
	prepare :: proc(t: ^testing.T, h: ^testui.Test_Handle(Cloud), s: ^renderer.Surface_Renderer) -> u64 {
		count := s.vertex_upload_count
		display, _ := alicorn.paint_display_list(h.runtime)
		testing.expect_value(t, renderer.Surface_Prepare(s, h.runtime, display, PART_WIDTH, PART_HEIGHT, 1, 1), .Ok)
		return s.vertex_upload_count-count
	}
	_ = prepare(t, &h, &s)
	app.projection = 1
	started := time.tick_now()
	_ = testui.refresh(&h)
	described := time.duration_microseconds(time.tick_since(started))
	testing.expect_value(t, prepare(t, &h, &s), 1)
	epoch, uploads, frames := h.description_epoch, u64(0), 0
	spent: f64
	for _ in 0..<200 {
		started = time.tick_now()
		_ = testui.advance_time(&h, 16*time.Millisecond)
		uploads += prepare(t, &h, &s)
		spent += time.duration_microseconds(time.tick_since(started))
		frames += 1
		if !alicorn.canvas_moving(h.runtime, app.node) { break }
	}
	testing.expect_value(t, uploads, 0)
	testing.expect_value(t, h.description_epoch, epoch)
	testing.expect(t, frames > 10 && frames < 200)
	when CANVAS_COSTS { fmt.printfln("cost: 5,000 parts: %.1f us to describe the change, then %.1f us for each of %d frames", described, spent/f64(frames), frames) }
	_ = described
}
