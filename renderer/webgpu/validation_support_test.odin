#+build !js
package webgpu_renderer

import "core:testing"
import alicorn "../../runtime"
import "vendor:wgpu"

// Shared offscreen readback helper for the validation mirrors. Targets use a
// render-attachment + copy-source RGBA8 texture and a map-read buffer whose
// row stride satisfies WebGPU's 256-byte copy alignment. The caller supplies a
// destination slice at least stride*height bytes; when the chosen widths are
// multiples of 64 the rows are already tightly packed.

Validation_Readback_Map :: struct {
	done: bool,
	status: wgpu.MapAsyncStatus,
}

validation_readback_mapped :: proc "c" (
	status: wgpu.MapAsyncStatus, _: wgpu.StringView, userdata1, _: rawptr,
) {
	state := cast(^Validation_Readback_Map)userdata1
	state.status, state.done = status, true
}

Validation_Target :: struct {
	texture: wgpu.Texture,
	view:    wgpu.TextureView,
	buffer:  wgpu.Buffer,
	width:   u32,
	height:  u32,
	stride:  u32,
	bytes:   u32,
}

validation_target_create :: proc(
	gpu: ^Webgpu_Test_GPU,
	format: wgpu.TextureFormat,
	width, height: u32,
) -> (target: Validation_Target, ok: bool) {
	if gpu == nil || gpu.device == nil || width == 0 || height == 0 { return }
	target.width, target.height = width, height
	target.stride = ((width*4+255)/256)*256
	target.bytes = target.stride*height
	target.texture = wgpu.DeviceCreateTexture(gpu.device, &wgpu.TextureDescriptor{
		usage={.RenderAttachment, .CopySrc}, dimension=._2D,
		size={width=width, height=height, depthOrArrayLayers=1},
		format=format, mipLevelCount=1, sampleCount=1,
	})
	if target.texture == nil { return }
	target.view = wgpu.TextureCreateView(target.texture)
	if target.view == nil { validation_target_destroy(gpu, &target); return }
	target.buffer = wgpu.DeviceCreateBuffer(gpu.device, &wgpu.BufferDescriptor{
		size=u64(target.bytes), usage={.CopyDst, .MapRead},
	})
	if target.buffer == nil { validation_target_destroy(gpu, &target); return }
	ok = true
	return
}

validation_target_destroy :: proc(gpu: ^Webgpu_Test_GPU, target: ^Validation_Target) {
	if target == nil { return }
	if target.buffer != nil { wgpu.BufferRelease(target.buffer) }
	if target.view != nil { wgpu.TextureViewRelease(target.view) }
	if target.texture != nil && gpu != nil && gpu.device != nil { wgpu.TextureRelease(target.texture) }
	target^ = {}
}

validation_color :: proc(background: [4]f32) -> wgpu.Color {
	return {f64(background[0]), f64(background[1]), f64(background[2]), f64(background[3])}
}

// webgpu_validation_render prepares and encodes one display list into target,
// submits it, waits for the readback copy, and fills pixels. It is the WebGPU
// counterpart of blend_validation_readback: no window or swapchain is used,
// and the production compositor, shaders, uploads, and submission contract are
// exercised unchanged.
webgpu_validation_render :: proc(
	gpu: ^Webgpu_Test_GPU,
	compositor: ^WebGPU_Compositor,
	rt: ^alicorn.Runtime,
	display: alicorn.Paint_Display_List_View,
	target: ^Validation_Target,
	scale_x, scale_y: f32,
	background: [4]f32,
	pixels: []u8,
) -> bool {
	if gpu == nil || compositor == nil || rt == nil || target == nil ||
	   len(pixels) < int(target.bytes) { return false }
	result := Compositor_Prepare(compositor, rt, display, target.width, target.height, scale_x, scale_y)
	if result != .Ok { return false }
	encoder := wgpu.DeviceCreateCommandEncoder(gpu.device)
	if encoder == nil { return false }
	defer wgpu.CommandEncoderRelease(encoder)
	result = Compositor_Encode(
		compositor, rt, display, target.view, target.width, target.height,
		scale_x, scale_y, encoder, true, validation_color(background),
	)
	if result != .Ok { Compositor_Abort_Submission(compositor); return false }
	source := wgpu.TexelCopyTextureInfo{texture=target.texture, aspect=.All}
	destination := wgpu.TexelCopyBufferInfo{
		buffer=target.buffer,
		layout={bytesPerRow=target.stride, rowsPerImage=target.height},
	}
	wgpu.CommandEncoderCopyTextureToBuffer(encoder, &source, &destination,
		&wgpu.Extent3D{width=target.width, height=target.height, depthOrArrayLayers=1})
	command := wgpu.CommandEncoderFinish(encoder)
	if command == nil { Compositor_Abort_Submission(compositor); return false }
	defer wgpu.CommandBufferRelease(command)
	wgpu.QueueSubmit(gpu.queue, {command})
	serial := Compositor_Commit_Submission(compositor, rt)
	if serial == 0 { return false }
	mapped: Validation_Readback_Map
	wgpu.BufferMapAsync(target.buffer, {.Read}, 0, uint(target.bytes), {
		mode=.AllowProcessEvents, callback=validation_readback_mapped, userdata1=&mapped,
	})
	_ = wgpu.DevicePoll(gpu.device, true)
	wgpu.InstanceProcessEvents(gpu.instance)
	if !mapped.done || mapped.status != .Success {
		_ = Compositor_Complete_Submission(compositor, serial)
		return false
	}
	mapped_bytes := wgpu.BufferGetMappedRangeSlice(target.buffer, 0, u8, uint(target.bytes))
	copy(pixels[:target.bytes], mapped_bytes)
	wgpu.BufferUnmap(target.buffer)
	return Compositor_Complete_Submission(compositor, serial)
}

// validation_render_runtime is the common case: a display list published by
// the Runtime. Hand-built display lists construct their own view.
validation_render_runtime :: proc(
	gpu: ^Webgpu_Test_GPU,
	compositor: ^WebGPU_Compositor,
	rt: ^alicorn.Runtime,
	target: ^Validation_Target,
	scale_x, scale_y: f32,
	background: [4]f32,
	pixels: []u8,
) -> bool {
	display, ok := alicorn.paint_display_list(rt)
	if !ok { return false }
	return webgpu_validation_render(gpu, compositor, rt, display, target, scale_x, scale_y, background, pixels)
}

validation_expect_pixel :: proc(
	t: ^testing.T,
	pixels: []u8,
	stride: int,
	x, y: int,
	expected: [4]u8,
	tolerance: int,
	label: string,
) -> bool {
	offset := y*stride+x*4
	if offset+3 >= len(pixels) { testing.expectf(t, false, "%s: pixel %d,%d outside readback", label, x, y); return false }
	actual := [4]u8{pixels[offset], pixels[offset+1], pixels[offset+2], pixels[offset+3]}
	ok := true
	for channel in 0..<4 {
		if abs(int(actual[channel])-int(expected[channel])) > tolerance { ok = false }
	}
	if !ok {
		testing.expectf(t, false, "%s: pixel %d,%d actual %v expected %v (tolerance %d)",
			label, x, y, actual, expected, tolerance)
	}
	return ok
}
