#+build !js
package capture_webgpu

import "core:fmt"
import "core:image"
import "core:image/png"
import "core:os"
import "core:testing"
import "core:time"
import alicorn "alicorn:runtime"
import "alicorn:testui"
import "alicorn:testui/capture"
import ui "alicorn:ui"

// Everything a surface owns goes where the surface goes. Features that pass alone
// can still disagree about where that is: a shadow whose softness was measured
// where the surface had been laid out ran ahead of it.

MOVE_WIDTH :: 260
MOVE_HEIGHT :: 160

Moving :: struct { x, y: f32, moved: alicorn.Motion_Vector2 }

draw_moving :: proc(app: ^Moving, ctx: ^ui.UI) {
	if ui.panel(ctx, key="page", width=MOVE_WIDTH, height=MOVE_HEIGHT, fill=ui.Color{0.75, 0.78, 0.8, 1}) {
		card: ui.Node_ID
		if ui.panel(ctx, key="card", width=110, height=110, padding=8, gap=4, radius=14, clip=true, fill=ui.Color{0.15, 0.2, 0.3, 1},
			stroke=ui.border(2, ui.Color{0.4, 0.7, 1, 1}, .Inside), shadow={offset={-6, 3}, softness=6, color={0, 0, 0, 0.8}}) {
			card = ui.current_container(ctx)
			if _, status := ui.motion_owner_begin(ctx, card); status == .Ok {
				_ = alicorn.motion_apply_intent(ctx.runtime, card,
					{translation=app.moved, has_translation=true, clip_policy=.Follow_Visual}, .Direct)
			}
			_ = ui.text(ctx, "Moving", key="label", size=14, color=ui.Color{1, 1, 1, 1})
			_ = ui.button(ctx, "Key", key="key", height=24, width=60)
			if ui.panel(ctx, key="inner", width=70, height=26, padding=3, radius=6, clip=true, fill=ui.Color{0.7, 0.3, 0.2, 1},
				shadow={softness=2, offset={2, 2}, color={0, 0, 0, 0.7}}) {
				if c := ui.canvas(ctx, "drawing", width=80, height=20); c.open {
					ui.canvas_gradient_push(&c, {0, 0}, {1, 0}, {{1, 1, 1, 0.1}, {1, 1, 1, 1}})
					ui.rectangle(&c, {0, 0, 1, 1}, {0.2, 1, 0.5, 1})
					ui.canvas_gradient_pop(&c)
					ui.glow(&c, {0.5, 0.5}, 12, {1, 1, 1, 0.8})
				}
			}
		}
		_ = alicorn.position_child(ctx, card, alicorn.positioned(app.x, app.y))
	}
}

@(private="file")
capture_write :: proc(img: capture.Image, path: string) {
	source := image.Image{width=img.width, height=img.height, channels=4, depth=8}
	append(&source.pixels, ..img.pixels)
	defer delete(source.pixels)
	_ = os.make_directory_all(CAPTURE_TEST_DIR)
	_ = png.save_to_file(path, &source)
}

// A surface that was moved must look like one that was laid out there. The
// distance is a whole number of pixels at every scale, so nothing may be rounded
// differently: not its shadow, border, focus ring, clips, text or drawing, nor
// what a child owns.
@(test)
test_moved_surface_equals_one_laid_out_there :: proc(t: ^testing.T) {
	for scale in ([4]f32{1, 1.25, 1.5, 2}) {
		app := Moving{x=40, y=20}
		h, status := testui.open(&app, alicorn.Program(Moving){render=draw_moving}, width=MOVE_WIDTH, height=MOVE_HEIGHT, scale=scale)
		defer testui.close(&h)
		if !testing.expect_value(t, status, testui.Status.Ok) { return }
		for _ in 0..<80 { _ = testui.advance_time(&h, 16*time.Millisecond) }
		_ = testui.press_key(&h, .Tab) // the focus ring of the key

		pictures: [2][2]capture.Image // [moved or laid out][renderer]
		defer for pair in pictures { for img in pair { img := img; capture.image_destroy(&img) } }
		draw_both :: proc(t: ^testing.T, h: ^testui.Test_Handle(Moving), out: ^[2]capture.Image) -> bool {
			first, second: bool
			out[0], first = picture(t, h, false)
			out[1], second = picture(t, h, true)
			return first && second
		}

		app.moved = {80, 20}
		_ = testui.refresh(&h)
		_ = testui.advance_time(&h, 16*time.Millisecond)
		if !draw_both(t, &h, &pictures[0]) { return }
		app.x, app.y, app.moved = app.x+80, app.y+20, {}
		_ = testui.refresh(&h)
		for _ in 0..<80 { _ = testui.advance_time(&h, 16*time.Millisecond) }
		if !draw_both(t, &h, &pictures[1]) { return }

		for a, renderer in pictures[0] {
			b := pictures[1][renderer]
			count, worst := differing(a, b)
			if count > 0 {
				capture_write(a, fmt.tprintf("%s/moved-%v-%v.png", CAPTURE_TEST_DIR, scale, renderer))
				capture_write(b, fmt.tprintf("%s/laid-%v-%v.png", CAPTURE_TEST_DIR, scale, renderer))
			}
			testing.expectf(t, count == 0, "%s at %v: %d pixels differ, by up to %d", a.renderer, scale, count, worst)
		}
	}
}

Drawer :: struct { shown: bool }

draw_drawer :: proc(app: ^Drawer, ctx: ^ui.UI) {
	if ui.panel(ctx, key="page", width=MOVE_WIDTH, height=MOVE_HEIGHT, fill=ui.Color{0.5, 0.5, 0.5, 1}) {
		if !app.shown { return }
		drawer: ui.Node_ID
		if ui.panel(ctx, key="drawer", width=100, height=MOVE_HEIGHT, clip=true, fill=ui.Color{1, 1, 1, 1},
			shadow={offset={-12, 0}, softness=2, color={0, 0, 0, 1}}) {
			drawer = ui.current_container(ctx)
			_ = ui.motion_presence(ctx, drawer, {100, 0})
		}
		_ = alicorn.position_child(ctx, drawer, alicorn.positioned(MOVE_WIDTH-100, 0))
	}
}

// How far the shadow reaches from the panel's edge, in logical pixels. The panel
// is lighter than the page and its shadow darker, however far both have faded in.
// found is false when too little of either can be seen to measure.
@(private="file")
shadow_reach :: proc(img: capture.Image) -> (reach, edge: f32, found: bool) {
	row := img.pixels[img.height/2*img.width*4:][:img.width*4]
	page := int(row[0])
	darkest := page
	for x in 0..<img.width { darkest = min(darkest, int(row[x*4])) }
	if page-darkest < 24 { return }
	first, panel := -1, -1
	for x in 0..<img.width {
		value := int(row[x*4])
		if first < 0 && page-value > (page-darkest)/2 { first = x }
		if first >= 0 && value > page { panel = x; break }
	}
	if panel < 0 { return }
	return f32(panel-first)/img.scale, f32(panel)/img.scale, true
}

// The settings drawer that showed the fault: while it slid in, out, or turned
// back halfway, there was a gap between it and its shadow.
@(test)
test_shadow_keeps_its_distance_from_a_moving_panel :: proc(t: ^testing.T) {
	// Every picture opens a device, so the renderer that never had the fault is
	// looked at once.
	for scale in ([3]f32{1, 1.25, 1.5}) {
		for gpu in ([2]bool{false, true}) {
			if !gpu && scale != 1.25 { continue }
			app := Drawer{shown=true}
			h, status := testui.open(&app, alicorn.Program(Drawer){render=draw_drawer}, width=MOVE_WIDTH, height=MOVE_HEIGHT, scale=scale)
			defer testui.close(&h)
			if !testing.expect_value(t, status, testui.Status.Ok) { return }
			for _ in 0..<80 { _ = testui.advance_time(&h, 16*time.Millisecond) }

			settled, ok := picture(t, &h, gpu)
			defer capture.image_destroy(&settled)
			if !ok { return }
			reach, home, found := shadow_reach(settled)
			if !testing.expect(t, found && reach > 10, "the settled drawer has a shadow") { return }

			// Out, turned back on the way, out again, and in from nothing.
			moving := 0
			for leg in ([4]struct { shown: bool, frames, drawn: int }{{false, 3, 3}, {true, 3, 3}, {false, 40, 4}, {true, 10, 10}}) {
				app.shown = leg.shown
				_ = testui.refresh(&h)
				for index in 0..<leg.frames {
					_ = testui.advance_time(&h, 16*time.Millisecond)
					if index >= leg.drawn { continue }
					img, drawn := picture(t, &h, gpu)
					defer capture.image_destroy(&img)
					if !drawn { return }
					now, edge, seen := shadow_reach(img)
					if !seen { continue }
					if edge > home+1 { moving += 1 }
					testing.expectf(t, abs(now-reach) <= 1.01/scale, "%s at %v: the panel is at %v and its shadow reaches %v, not %v",
						img.renderer, scale, edge, now, reach)
				}
			}
			testing.expectf(t, moving >= 6, "%d frames showed the drawer on its way", moving)
		}
	}
}

// With reduced motion there is no way to go: it is there with its shadow.
@(test)
test_shadow_with_reduced_motion :: proc(t: ^testing.T) {
	app := Drawer{}
	h, status := testui.open(&app, alicorn.Program(Drawer){render=draw_drawer}, width=MOVE_WIDTH, height=MOVE_HEIGHT)
	defer testui.close(&h)
	if !testing.expect_value(t, status, testui.Status.Ok) { return }
	observation := alicorn.style_root_accessibility_observation_get(h.runtime)
	observation.preferences.reduce_motion = true
	_ = testui.set_appearance(&h, observation)
	app.shown = true
	_ = testui.refresh(&h)
	a, ok := picture(t, &h, true)
	defer capture.image_destroy(&a)
	for _ in 0..<80 { _ = testui.advance_time(&h, 16*time.Millisecond) }
	b, again := picture(t, &h, true)
	defer capture.image_destroy(&b)
	if !ok || !again { return }
	reach, edge, found := shadow_reach(a)
	testing.expectf(t, found && reach > 10 && edge == MOVE_WIDTH-100, "%v at %v", reach, edge)
	testing.expect(t, string(a.pixels) == string(b.pixels))
}
