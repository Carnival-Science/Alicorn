#+build !js
package capture_webgpu

import "core:fmt"
import "core:testing"
import alicorn "alicorn:runtime"
import "alicorn:testui"
import "alicorn:testui/capture"
import scenes "alicorn:tests/fixtures/canvas_quality"
import ui "alicorn:ui"

// Every scene in one window, each on whole pixels at the scales below.
SHEET_CELL :: [2]int{256, 176}
SHEET_COLUMNS :: 5

Sheet :: struct { scenes: [scenes.Name]scenes.Scene }

draw_sheet :: proc(app: ^Sheet, ctx: ^ui.UI) {
	if ui.column(ctx, padding=0, gap=0) {
		for &s, name in app.scenes {
			c := ui.canvas(ctx, fmt.tprint(name), width=s.size.x, height=s.size.y)
			_ = alicorn.position_child(ctx, c.node, alicorn.positioned(f32(int(name)%SHEET_COLUMNS*SHEET_CELL.x), f32(int(name)/SHEET_COLUMNS*SHEET_CELL.y)))
			if c.open { scenes.describe(&s, &c) }
		}
	}
}

// The accuracy of a canvas is measured on what a rasterizer makes of its vertices.
// This is that a graphics card, driven by either renderer, makes the same of them.
@(test)
test_a_canvas_is_what_its_vertices_say :: proc(t: ^testing.T) {
	sheet: Sheet
	for name in scenes.Name { sheet.scenes[name] = scenes.make_scene(name) }
	rows := (len(scenes.Name)+SHEET_COLUMNS-1)/SHEET_COLUMNS
	for scale in ([?]f32{1, 1.25, 2}) {
		h, status := testui.open(&sheet, alicorn.Program(Sheet){render=draw_sheet}, width=SHEET_CELL.x*SHEET_COLUMNS, height=SHEET_CELL.y*rows, scale=scale)
		defer testui.close(&h)
		if !testing.expect_value(t, status, testui.Status.Ok) { return }
		pictures: [2]capture.Image
		defer for &img in pictures { capture.image_destroy(&img) }
		for &img, i in pictures {
			if i == 1 { use() }
			defer capture.set_renderer(nil)
			problem: string
			img, problem = capture.draw(&h)
			if !testing.expect(t, problem == "", problem) { return }
			if CAPTURE_TEST_DIR != "" { capture_write(img, fmt.tprintf("%s/canvas-%v-%s.png", CAPTURE_TEST_DIR, scale, "webgpu" if i == 1 else "sdl")) }
		}
		for name in scenes.Name {
			want, _ := scenes.draw(&sheet.scenes[name], scale)
			left := int(f32(int(name)%SHEET_COLUMNS*SHEET_CELL.x)*scale)
			top := int(f32(int(name)/SHEET_COLUMNS*SHEET_CELL.y)*scale)
			for got in pictures {
				back := got.pixels[(got.width-1)*4:] // nothing is drawn in this corner
				far, worst, sum := 0, f32(0), f32(0)
				for p, i in want.pixels {
					x, y := left+i%want.width, top+i/want.width
					most: f32
					for channel in 0..<3 {
						expected := p[channel]+f32(back[channel])/255*(1-p.a)
						most = max(most, abs(f32(got.pixels[(y*got.width+x)*4+channel])/255-expected))
					}
					worst = max(worst, most)
					sum += most
					// A corner that rounds the other way moves the edge of one pixel.
					if most > 0.06 { far += 1 }
				}
				mean := sum/f32(len(want.pixels))
				testing.expectf(t, mean < 0.004 && far <= len(want.pixels)/2000, "%s: %v at %v: %v pixels differ, mean %.4f, worst %.3f",
					got.renderer, name, scale, far, mean, worst)
			}
		}
	}
}
