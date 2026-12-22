#+build !js
package webgpu_renderer

import "core:testing"
import alicorn "../../runtime"
import color_reference "../../tests/fixtures/color_reference"
import "vendor:wgpu"

@(test)
test_color_reference_webgpu_pixels :: proc(t: ^testing.T) {
	gpu: Webgpu_Test_GPU
	defer webgpu_test_gpu_close(&gpu)
	if !testing.expect(t, webgpu_test_gpu_open(&gpu), "color validation requires a WebGPU adapter") { return }
	size :: u32(color_reference.SIZE)
	stride := ((size*4+255)/256)*256
	rt := alicorn.new_runtime({0, 0, color_reference.SIZE, color_reference.SIZE})
	defer alicorn.destroy_runtime(&rt)
	if !testing.expect(t, color_reference.build(&rt), "the color scene must build") { return }
	display, display_ok := alicorn.paint_display_list(&rt)
	if !testing.expect(t, display_ok, "the color scene must publish paint") { return }
	pixels := webgpu_test_render(t, &gpu, &rt, display, size, stride)
	defer delete(pixels)
	if len(pixels) == 0 { return }
	testing.expect_value(t, color_reference.check_pixels("webgpu", pixels, int(stride)), 0)
}

// Renders one display list on black and returns the RGBA8 pixels.
webgpu_test_render :: proc(
	t: ^testing.T, gpu: ^Webgpu_Test_GPU, rt: ^alicorn.Runtime,
	display: alicorn.Paint_Display_List_View, size, stride: u32, scale: f32 = 1,
) -> []u8 {
	byte_count := stride*size
	compositor, created := Compositor_Create(gpu.device, gpu.queue, .RGBA8Unorm)
	if !testing.expect(t, created, "compositor must initialize") { return nil }
	defer Compositor_Destroy(&compositor)
	texture := wgpu.DeviceCreateTexture(gpu.device, &wgpu.TextureDescriptor{
		usage={.RenderAttachment, .CopySrc}, dimension=._2D,
		size={width=size, height=size, depthOrArrayLayers=1},
		format=.RGBA8Unorm, mipLevelCount=1, sampleCount=1,
	})
	if !testing.expect(t, texture != nil, "texture must initialize") { return nil }
	defer wgpu.TextureRelease(texture)
	view := wgpu.TextureCreateView(texture)
	if !testing.expect(t, view != nil, "view must initialize") { return nil }
	defer wgpu.TextureViewRelease(view)
	buffer := wgpu.DeviceCreateBuffer(gpu.device, &wgpu.BufferDescriptor{
		size=u64(byte_count), usage={.CopyDst, .MapRead},
	})
	if !testing.expect(t, buffer != nil, "readback buffer must initialize") { return nil }
	defer wgpu.BufferRelease(buffer)
	if !testing.expect_value(t, Compositor_Prepare(&compositor, rt, display, size, size, scale, scale), Compositor_Result.Ok) { return nil }
	encoder := wgpu.DeviceCreateCommandEncoder(gpu.device)
	if !testing.expect(t, encoder != nil, "encoder must initialize") { return nil }
	defer wgpu.CommandEncoderRelease(encoder)
	result := Compositor_Encode(&compositor, rt, display, view, size, size, scale, scale, encoder, true, {0, 0, 0, 1})
	if !testing.expect_value(t, result, Compositor_Result.Ok) { Compositor_Abort_Submission(&compositor); return nil }
	source := wgpu.TexelCopyTextureInfo{texture=texture, aspect=.All}
	destination := wgpu.TexelCopyBufferInfo{buffer=buffer, layout={bytesPerRow=stride, rowsPerImage=size}}
	wgpu.CommandEncoderCopyTextureToBuffer(encoder, &source, &destination,
		&wgpu.Extent3D{width=size, height=size, depthOrArrayLayers=1})
	command := wgpu.CommandEncoderFinish(encoder)
	if !testing.expect(t, command != nil, "command buffer must initialize") { Compositor_Abort_Submission(&compositor); return nil }
	defer wgpu.CommandBufferRelease(command)
	wgpu.QueueSubmit(gpu.queue, {command})
	serial := Compositor_Commit_Submission(&compositor, rt)
	if !testing.expect(t, serial != 0, "submission must be acknowledged") { return nil }
	mapped: Rounded_Readback_Map
	wgpu.BufferMapAsync(buffer, {.Read}, 0, uint(byte_count), {
		mode=.AllowProcessEvents, callback=rounded_readback_mapped, userdata1=&mapped,
	})
	_ = wgpu.DevicePoll(gpu.device, true)
	wgpu.InstanceProcessEvents(gpu.instance)
	if !testing.expect(t, mapped.done && mapped.status == .Success, "readback must complete") { return nil }
	defer wgpu.BufferUnmap(buffer)
	pixels := make([]u8, int(byte_count))
	copy(pixels, wgpu.BufferGetMappedRangeSlice(buffer, 0, u8, uint(byte_count)))
	_ = Compositor_Complete_Submission(&compositor, serial)
	return pixels
}
