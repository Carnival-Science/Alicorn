#+build !js
package capture_webgpu

import "core:testing"
import alicorn "alicorn:runtime"
import "alicorn:testui"
import "alicorn:testui/capture"
import ui "alicorn:ui"

@(private="file")
Ground :: struct { shape: ui.Canvas_Area_Shape }

@(private="file")
draw_ground :: proc(app: ^Ground, ctx: ^ui.UI) {
	if ui.panel(ctx, key="page", width=300, height=200, padding=20, fill=ui.Color{0.1, 0.1, 0.12, 1}) {
		if c := ui.canvas(ctx, "ground", width=200, height=100); c.open {
			_ = ui.canvas_targets(&c, {label="Ground", area={shape=app.shape, color={0, 1, 0, 1}}})
			for _ in ui.canvas_event_next(&c) {}
			ui.circle(&c, {0.5, 0.5}, 10, {0.5, 0.5, 0.9, 1})
		}
	}
}

// The outline is seen while it is drawn, over the canvas and not beyond it, and
// nothing is left of it.
@(test)
test_an_area_is_seen_while_it_is_drawn :: proc(t: ^testing.T) {
	for shape in ([?]ui.Canvas_Area_Shape{.Rectangle, .Outline}) {
		app := Ground{shape}
		h, status := testui.open(&app, draw_ground, width=300, height=200)
		defer testui.close(&h)
		if !testing.expect_value(t, status, testui.Status.Ok) { return }
		for use in ([?]bool{false, true}) {
			before, first := picture(t, &h, use)
			defer capture.image_destroy(&before)
			testing.expect_value(t, testui.drag_through(&h, {{30, 30}, {100, 30}, {100, 90}, {290, 90}}, release=false), testui.Status.Ok)
			during, second := picture(t, &h, use)
			defer capture.image_destroy(&during)
			testing.expect_value(t, testui.step(&h, testui.Input{kind=.Pointer, pointer={kind=.Up, x=290, y=90, button=alicorn.POINTER_BUTTON_PRIMARY}}), testui.Status.Ok)
			after, third := picture(t, &h, use)
			defer capture.image_destroy(&after)
			if !first || !second || !third { return }
			// On the bottom edge of the rectangle, or the last stretch of the outline.
			line, _ := capture.image_pixel(during, 180, 90)
			testing.expectf(t, line.g > 120 && line.r < 60, "%v %s: %v", shape, during.renderer, line)
			beyond, _ := capture.image_pixel(during, 240, 90)
			ground, _ := capture.image_pixel(before, 240, 90)
			testing.expect_value(t, beyond, ground)
			count, worst := differing(before, after)
			testing.expectf(t, count == 0, "%v %s: %d pixels stayed, by up to %d", shape, after.renderer, count, worst)
		}
	}
}
