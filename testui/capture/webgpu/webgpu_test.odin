#+build !js
package capture_webgpu

import "core:fmt"
import "core:os"
import "core:strings"
import "core:testing"
import alicorn "alicorn:runtime"
import sdl_gpu "alicorn:native/sdl_gpu"
import "alicorn:testui"
import "alicorn:testui/capture"
import capture_sdl_gpu "alicorn:testui/capture/sdl_gpu"
import ui "alicorn:ui"

// -define:CAPTURE_TEST_DIR=<directory> keeps what these tests write.
CAPTURE_TEST_DIR :: #config(CAPTURE_TEST_DIR, "out/capture-tests")

// This package compares the WebGPU and SDL_GPU capture paths. An explicit
// SDL_GPU override build compiles out the WebGPU compositor, so the parity
// tests belong to the default WebGPU build.
RENDERER :: #config(ALICORN_RENDERER, "webgpu")
SDL_GPU_BUILD :: RENDERER == "sdl_gpu" || RENDERER == "sdl-gpu" || RENDERER == "SDL_GPU" || RENDERER == "SDL-GPU" || RENDERER == "sdlgpu"

WIDTH :: 360
HEIGHT :: 300

// The two renderers are different code, so edges may round differently. A pixel
// counts as different past CHANNEL_TOLERANCE, and DIFFERENT_LIMIT is the share
// of the frame that may differ. A missing element is far larger than either.
CHANNEL_TOLERANCE :: 8
DIFFERENT_LIMIT :: 0.002

@(private="file")
Scene :: struct { name: ui.Text_Buffer, agree: bool, volume: f32 }

@(private="file")
scene_render :: proc(app: ^Scene, ctx: ^ui.UI) {
	if ui.panel(ctx, width=-1, height=-1, padding=20, gap=12, fill=ui.Color{0.09, 0.1, 0.14, 1}) {
		ui.text(ctx, "Two renderers, one frame", size=22)
		ui.text(ctx, "Small muted text: Quick brown fox 0123456789", size=12,
			color=ui.style_color(ctx, .Muted_Text))
		if ui.panel(ctx, key="card", width=-1, padding=14, gap=8, radius=12,
			fill=ui.Color{0.16, 0.2, 0.3, 1}, stroke=ui.border(2, ui.Color{0.4, 0.7, 1, 1}, .Inside)) {
			ui.text_field(ctx, "Name", &app.name, key="name")
			_ = ui.checkbox(ctx, "Agree", &app.agree, key="agree")
			if ui.row(ctx, gap=8, height=32) {
				_ = ui.button(ctx, "Save", variant=.Primary)
				_ = ui.button(ctx, "Delete", variant=.Danger)
			}
		}
	}
}

@(private)
differing :: proc(a, b: capture.Image) -> (count, worst: int) {
	for at := 0; at < len(a.pixels); at += 4 {
		delta := 0
		for channel in 0..<4 { delta = max(delta, abs(int(a.pixels[at+channel])-int(b.pixels[at+channel]))) }
		if delta > CHANNEL_TOLERANCE { count += 1 }
		worst = max(worst, delta)
	}
	return
}

// Capture must draw the same picture whichever renderer is selected, so that
// moving applications to WebGPU does not change or lose what they can inspect.
// WebGPU is the default, so use() is a compatibility no-op and the SDL_GPU
// reference is selected through its explicit package.
@(test)
test_webgpu_capture_matches_sdl_gpu_capture :: proc(t: ^testing.T) {
	when !SDL_GPU_BUILD {
	name, _ := ui.text_buffer("Ada")
	app := Scene{name=name, agree=true}
	defer ui.text_buffer_destroy(&app.name)
	h, status := testui.open(&app, alicorn.Program(Scene){render=scene_render}, width=WIDTH, height=HEIGHT, scale=1.5)
	defer testui.close(&h)
	testing.expect_value(t, status, testui.Status.Ok)
	testing.expect_value(t, testui.press_key(&h, .Tab), testui.Status.Ok)

	capture_sdl_gpu.use()
	defer capture.set_renderer(nil)
	reference, reference_problem := capture.draw(&h)
	defer capture.image_destroy(&reference)
	problem := capture.take(&h, fmt.tprintf("%s/parity-sdl-gpu", CAPTURE_TEST_DIR))
	testing.expect(t, problem == "", problem)

	capture.set_renderer(nil)
	use() // Deprecated no-op: WebGPU is already the default.
	drawn, drawn_problem := capture.draw(&h)
	defer capture.image_destroy(&drawn)
	again, again_problem := capture.draw(&h)
	defer capture.image_destroy(&again)
	problem = capture.take(&h, fmt.tprintf("%s/parity-webgpu", CAPTURE_TEST_DIR))
	testing.expect(t, problem == "", problem)

	if !testing.expect(t, reference_problem == "", reference_problem) { return }
	if !testing.expect(t, drawn_problem == "" && again_problem == "", drawn_problem) { return }
	testing.expect(t, strings.has_prefix(drawn.renderer, "WebGPU "), drawn.renderer)
	testing.expect(t, strings.has_prefix(reference.renderer, "SDL_GPU "), reference.renderer)
	testing.expect(t, string(drawn.pixels) == string(again.pixels), "the same frame must draw the same pixels")
	if !testing.expect_value(t, len(drawn.pixels), len(reference.pixels)) { return }
	count, worst := differing(reference, drawn)
	total := reference.width*reference.height
	fmt.printfln("capture parity: %s | %s | %d of %d pixels differ, worst channel %d",
		reference.renderer, drawn.renderer, count, total, worst)
	testing.expect(t, f64(count) <= DIFFERENT_LIMIT*f64(total),
		fmt.tprintf("%d of %d pixels differ between the renderers", count, total))

	data, _ := os.read_entire_file(fmt.tprintf("%s/parity-webgpu.json", CAPTURE_TEST_DIR), context.temp_allocator)
	testing.expect(t, strings.contains(string(data), "WebGPU "), "the tree names the renderer that drew it")
	}
}

// The default renderer needs no opt-in package or call anymore.
@(test)
test_capture_default_is_webgpu :: proc(t: ^testing.T) {
	when !SDL_GPU_BUILD {
	name, _ := ui.text_buffer("Ada")
	app := Scene{name=name, agree=true}
	defer ui.text_buffer_destroy(&app.name)
	h, status := testui.open(&app, alicorn.Program(Scene){render=scene_render}, width=WIDTH, height=HEIGHT, scale=1.5)
	defer testui.close(&h)
	testing.expect_value(t, status, testui.Status.Ok)
	capture.set_renderer(nil)
	img, problem := capture.draw(&h)
	defer capture.image_destroy(&img)
	if !testing.expect(t, problem == "", problem) { return }
	testing.expect(t, strings.has_prefix(img.renderer, "WebGPU "), img.renderer)
	}
}

// picture draws with one renderer without selecting it for the process: tests
// run at the same time, and only the one above may change the selection.
@(private)
picture :: proc(t: ^testing.T, h: ^testui.Test_Handle($T), gpu: bool) -> (img: capture.Image, ok: bool) {
	display, described := testui.presentation(h)
	if !testing.expect(t, described) { return }
	img = {width=int(f32(h.viewport_width)*h.scale+0.5), height=int(f32(h.viewport_height)*h.scale+0.5), scale=h.scale}
	problem: string
	if gpu {
		img.pixels, img.renderer, problem = capture.Render_WebGPU(h.runtime, display, u32(img.width), u32(img.height), h.scale, context.allocator)
	} else {
		img.pixels, img.renderer, problem = sdl_gpu.Render_Offscreen(h.runtime, display.commands, u32(img.width), u32(img.height), h.scale, context.allocator)
	}
	return img, testing.expect(t, problem == "", problem)
}
