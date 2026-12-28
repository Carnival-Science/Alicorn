#+build !js
// Package capture_sdl_gpu selects the reference SDL_GPU offscreen renderer for
// alicorn:testui/capture. WebGPU is the default; import this package and call
// use() only to validate or inspect the SDL_GPU drawing explicitly.
//
//	sdl_gpu.use()
//	if capture.command_line(&app, program) { return }
package capture_sdl_gpu

import "core:mem"
import alicorn "alicorn:runtime"
import renderer "alicorn:native/sdl_gpu"
import "alicorn:testui/capture"

// Tests run on worker threads, where macOS will not start SDL video. A failure
// here is reported by the first capture.
when ODIN_TEST {
	@(init, private)
	start_video_for_tests :: proc "contextless" () { _ = renderer.Offscreen_Video_Start() }
}

render :: proc(
	rt: ^alicorn.Runtime,
	display: alicorn.Paint_Display_List_View,
	width, height: u32,
	scale: f32,
	allocator: mem.Allocator,
) -> (pixels: []u8, renderer_name, problem: string) {
	return renderer.Render_Offscreen(rt, display.commands, width, height, scale, allocator)
}

// use selects the SDL_GPU renderer for subsequent captures, for the whole program.
use :: proc() { capture.set_renderer(render) }
