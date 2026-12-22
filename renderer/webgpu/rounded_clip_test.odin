#+build !js
package webgpu_renderer

import "core:testing"
import alicorn "../../runtime"
import scene "../../tests/fixtures/rounded_clip_scene"
import "vendor:wgpu"

Rounded_Readback_Map :: struct { done: bool, status: wgpu.MapAsyncStatus }

rounded_readback_mapped :: proc "c" (
	status: wgpu.MapAsyncStatus, _: wgpu.StringView, userdata, _: rawptr,
) {
	state := cast(^Rounded_Readback_Map)userdata
	state.status, state.done = status, true
}

@(test)
test_rounded_clip_webgpu_pixels :: proc(t: ^testing.T) {
	gpu: Webgpu_Test_GPU
	defer webgpu_test_gpu_close(&gpu)
	if !testing.expect(t, webgpu_test_gpu_open(&gpu), "rounded clip validation requires a WebGPU adapter") { return }
	for scale in ([4]f32{1, 1.25, 1.5, 2}) {
		rounded_webgpu_pixels(t, &gpu, false, scale)
		rounded_webgpu_pixels(t, &gpu, true, scale)
	}
	rounded_webgpu_pixels(t, &gpu, false, 1, negative=true)
}

rounded_webgpu_pixels :: proc(t: ^testing.T, gpu: ^Webgpu_Test_GPU, scrolling: bool, scale: f32, negative := false) {
	size := u32(128*scale)
	stride := ((size*4+255)/256)*256
	byte_count := stride*size
	rt := alicorn.new_runtime({0,0,128,128})
	defer alicorn.destroy_runtime(&rt)
	fixture := scene.build_scroll(&rt) if scrolling else scene.build(&rt)
	reference := scene.oracle(&rt, fixture) if !scrolling else scene.Oracle{}
	// Seed the old rectangular-only behavior without changing the expected
	// contours or rebuilding the retained display.
	if negative { rt.nodes[fixture.inner].style.clip = false }
	display, display_ok := alicorn.paint_display_list(&rt)
	if !testing.expect(t, display_ok, "fixture must publish paint") { return }
	compositor, created := Compositor_Create(gpu.device, gpu.queue, .RGBA8Unorm)
	if !testing.expect(t, created, "compositor must initialize") { return }
	defer Compositor_Destroy(&compositor)
	texture := wgpu.DeviceCreateTexture(gpu.device, &wgpu.TextureDescriptor{
		usage={.RenderAttachment, .CopySrc}, dimension=._2D,
		size={width=size, height=size, depthOrArrayLayers=1},
		format=.RGBA8Unorm, mipLevelCount=1, sampleCount=1,
	})
	if !testing.expect(t, texture != nil, "texture must initialize") { return }
	defer wgpu.TextureRelease(texture)
	view := wgpu.TextureCreateView(texture)
	if !testing.expect(t, view != nil, "view must initialize") { return }
	defer wgpu.TextureViewRelease(view)
	buffer := wgpu.DeviceCreateBuffer(gpu.device, &wgpu.BufferDescriptor{
		size=u64(byte_count), usage={.CopyDst, .MapRead},
	})
	if !testing.expect(t, buffer != nil, "readback buffer must initialize") { return }
	defer wgpu.BufferRelease(buffer)
	result := Compositor_Prepare(&compositor, &rt, display, size, size, scale, scale)
	if !testing.expect_value(t, result, Compositor_Result.Ok) { return }
	encoder := wgpu.DeviceCreateCommandEncoder(gpu.device)
	if !testing.expect(t, encoder != nil, "encoder must initialize") { return }
	defer wgpu.CommandEncoderRelease(encoder)
	result = Compositor_Encode(&compositor, &rt, display, view, size, size, scale, scale, encoder, true, {0,0,0,1})
	if !testing.expect_value(t, result, Compositor_Result.Ok) { Compositor_Abort_Submission(&compositor); return }
	source := wgpu.TexelCopyTextureInfo{texture=texture, aspect=.All}
	destination := wgpu.TexelCopyBufferInfo{buffer=buffer,
		layout={bytesPerRow=stride, rowsPerImage=size}}
	wgpu.CommandEncoderCopyTextureToBuffer(encoder, &source, &destination,
		&wgpu.Extent3D{width=size, height=size, depthOrArrayLayers=1})
	command := wgpu.CommandEncoderFinish(encoder)
	if !testing.expect(t, command != nil, "command buffer must initialize") { Compositor_Abort_Submission(&compositor); return }
	defer wgpu.CommandBufferRelease(command)
	wgpu.QueueSubmit(gpu.queue, {command})
	serial := Compositor_Commit_Submission(&compositor, &rt)
	if !testing.expect(t, serial != 0, "submission must be acknowledged") { return }
	mapped: Rounded_Readback_Map
	wgpu.BufferMapAsync(buffer, {.Read}, 0, uint(byte_count), {
		mode=.AllowProcessEvents, callback=rounded_readback_mapped, userdata1=&mapped,
	})
	_ = wgpu.DevicePoll(gpu.device, true)
	wgpu.InstanceProcessEvents(gpu.instance)
	if !testing.expect(t, mapped.done && mapped.status == .Success, "readback must complete") { return }
	defer wgpu.BufferUnmap(buffer)
	pixels := wgpu.BufferGetMappedRangeSlice(buffer, 0, u8, uint(byte_count))
	ok: bool
	checked, failed: int
	if scrolling {
		ok, checked, failed = scene.check_scroll_pixels(&rt, fixture, pixels, int(size), int(size), int(stride), scale)
	} else {
		ok, checked, failed = scene.check_pixels(reference, pixels, int(size), int(size), int(stride), scale, !negative)
	}
	if negative {
		testing.expectf(t, !ok && failed > 0, "rectangular-only negative control must fail: checked=%d failed=%d", checked, failed)
	} else {
		testing.expectf(t, ok, "rounded clip pixel comparison: checked=%d failed=%d", checked, failed)
	}
	_ = Compositor_Complete_Submission(&compositor, serial)
}
