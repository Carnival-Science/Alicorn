#+build !js
package webgpu_renderer

import base "base:runtime"
import "core:log"
import "core:testing"
import alicorn "../../runtime"
import "vendor:wgpu"

// Overlapping color spans need a winner for each byte of text, which the text
// pass builds in temporary memory whenever the mesh changes. Hosts present on a
// thread whose temporary arena they never reset, so it has to be released.
@(test)
test_webgpu_presenter_leaves_the_thread_temp_arena_as_it_was :: proc(t: ^testing.T) {
	gpu: Webgpu_Test_GPU
	defer webgpu_test_gpu_close(&gpu)
	if !webgpu_test_gpu_open(&gpu) {
		log.warn("no WebGPU adapter; presenter temporary memory not checked")
		return
	}
	rt := alicorn.new_runtime(alicorn.Rect{0, 0, 320, 120})
	defer alicorn.destroy_runtime(&rt)
	if !testing.expect(t, alicorn.text_engine_load_font(&rt.text_engine, WEBGPU_TEXT_SPAN_TEST_FONT),
		"the fixture should load a shaped font") { return }
	presenter, created := WebGPU_Presenter_Create(gpu.device, gpu.queue, .RGBA8Unorm, &rt)
	if !testing.expect(t, created, "the presenter should initialize") { return }
	defer WebGPU_Presenter_Destroy(&presenter)
	texture := wgpu.DeviceCreateTexture(gpu.device, &wgpu.TextureDescriptor{
		usage={.RenderAttachment}, dimension=._2D, size={width=320, height=120, depthOrArrayLayers=1},
		format=.RGBA8Unorm, mipLevelCount=1, sampleCount=1,
	})
	defer wgpu.TextureRelease(texture)
	view := wgpu.TextureCreateView(texture)
	defer wgpu.TextureViewRelease(view)

	// The runner installs its own temporary allocator; hosts use the default.
	previous := context.temp_allocator
	context.temp_allocator = base.default_temp_allocator(&base.global_default_temp_allocator_data)
	defer context.temp_allocator = previous
	arena := &base.global_default_temp_allocator_data.arena

	for frame in 0..<4 {
		spans := []alicorn.Text_Paint_Span{
			{start=0, end=9, color=alicorn.Color{0.4, 0.2, f32(frame)*0.2, 1}, color_set=true},
			{start=5, end=9, color=alicorn.Color{0.1, 0.3, 0.7, 1}, color_set=true},
		}
		alicorn.invalidate_root(&rt, "span colors changed")
		webgpu_text_span_test_row(&rt, spans)
		display, ok := alicorn.paint_display_list(&rt)
		if !testing.expect(t, ok, "the runtime should publish a display list") { return }
		encoder := wgpu.DeviceCreateCommandEncoder(gpu.device)
		defer wgpu.CommandEncoderRelease(encoder)
		used := arena.total_used
		testing.expect_value(t, WebGPU_Presenter_Encode(&presenter, display, encoder, view, 320, 120, 1, 1), WebGPU_Presenter_Result.Ok)
		testing.expect_value(t, arena.total_used, used)
		WebGPU_Presenter_Cancel_Frame(&presenter)
	}
}
