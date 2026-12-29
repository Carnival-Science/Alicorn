#+build !js
package webgpu_renderer

import "core:log"
import "core:testing"
import alicorn "../../runtime"
import "vendor:wgpu"

// A lost device is freed only when the last handle to it and to its resources is
// released. The report counts the handles wgpu-native still holds.
@(test)
test_webgpu_presenter_releases_every_handle_after_device_loss :: proc(t: ^testing.T) {
	// A loss Alicorn is told of can leave the device usable (simulated) or not.
	for unusable in ([2]bool{false, true}) {
		gpu: Webgpu_Test_GPU
		defer webgpu_test_gpu_close(&gpu)
		if !webgpu_test_gpu_open(&gpu) {
			log.warn("no WebGPU adapter; release after device loss not checked")
			return
		}
		rt := alicorn.new_runtime(alicorn.Rect{0, 0, 320, 120})
		defer alicorn.destroy_runtime(&rt)
		if !testing.expect(t, alicorn.text_engine_load_font(&rt.text_engine, WEBGPU_TEXT_SPAN_TEST_FONT)) { return }
		webgpu_text_atlas_test_rows(&rt, {"alpha", "bravo"})
		display, display_ok := alicorn.paint_display_list(&rt)
		if !testing.expect(t, display_ok) { return }

		before := wgpu.GenerateReport(gpu.instance).hub
		presenter, created := WebGPU_Presenter_Create(gpu.device, gpu.queue, .RGBA8Unorm, &rt)
		if !testing.expect(t, created) { return }
		{
			target := wgpu.DeviceCreateTexture(gpu.device, &wgpu.TextureDescriptor{
				usage={.RenderAttachment}, dimension=._2D, size={320, 120, 1}, format=.RGBA8Unorm,
				mipLevelCount=1, sampleCount=1,
			})
			defer wgpu.TextureRelease(target)
			view := wgpu.TextureCreateView(target)
			defer wgpu.TextureViewRelease(view)
			encoder := wgpu.DeviceCreateCommandEncoder(gpu.device)
			defer wgpu.CommandEncoderRelease(encoder)
			testing.expect_value(t, WebGPU_Presenter_Encode(&presenter, display, encoder, view, 320, 120, 1, 1, true),
				WebGPU_Presenter_Result.Ok)
			WebGPU_Presenter_Cancel_Frame(&presenter)
		}
		used := wgpu.GenerateReport(gpu.instance).hub
		testing.expect(t, used.textures.numKeptFromUser > before.textures.numKeptFromUser &&
			used.buffers.numKeptFromUser > before.buffers.numKeptFromUser, "the fixture must create GPU resources")

		if unusable { wgpu.DeviceDestroy(gpu.device) }
		testing.expect(t, WebGPU_Presenter_Destroy_After_Device_Loss(&presenter))
		wgpu.QueueRelease(gpu.queue)
		wgpu.DeviceRelease(gpu.device)
		gpu.queue, gpu.device = nil, nil

		after := wgpu.GenerateReport(gpu.instance).hub
		counts := [?]struct{name: string, kept: uint}{
			{"devices", after.devices.numKeptFromUser}, {"queues", after.queues.numKeptFromUser},
			{"textures", after.textures.numKeptFromUser}, {"texture views", after.textureViews.numKeptFromUser},
			{"buffers", after.buffers.numKeptFromUser}, {"samplers", after.samplers.numKeptFromUser},
			{"bind groups", after.bindGroups.numKeptFromUser}, {"bind group layouts", after.bindGroupLayouts.numKeptFromUser},
			{"pipeline layouts", after.pipelineLayouts.numKeptFromUser}, {"render pipelines", after.renderPipelines.numKeptFromUser},
			{"shader modules", after.shaderModules.numKeptFromUser},
		}
		for count in counts {
			testing.expectf(t, count.kept == 0, "%d %s outlived the lost device (unusable=%v)", count.kept, count.name, unusable)
		}
	}
}
