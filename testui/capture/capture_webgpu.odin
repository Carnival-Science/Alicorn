#+build !js
package capture

import "base:runtime"
import "core:fmt"
import "core:mem"
import "core:strings"
import "core:sync"
import "core:time"
import alicorn "alicorn:runtime"
import webgpu_renderer "alicorn:renderer/webgpu"
import "vendor:wgpu"

// The WebGPU compositor draws a captured frame offscreen. It is the default
// renderer, matching the native ui.run host; testui/capture/sdl_gpu selects the
// reference SDL_GPU renderer explicitly. An SDL_GPU override build compiles this
// file out so no static vendor:wgpu contradicts static AccessKit.

when !SDL_GPU_RENDERER {

// What a WebGPU window clears to before drawing.
CLEAR :: wgpu.Color{0.04, 0.06, 0.08, 1}

// The API a native WebGPU window tries first, so capture draws through the same one.
@(private="file")
PREFERRED_BACKEND :: wgpu.BackendType.D3D12 when ODIN_OS == .Windows else
	wgpu.BackendType.Metal when ODIN_OS == .Darwin else
	wgpu.BackendType.Vulkan

@(private="file")
FORMAT :: wgpu.TextureFormat.RGBA8Unorm

@(private="file")
WAIT_LIMIT :: 10*time.Second

@(private="file")
render_webgpu_mutex: sync.Mutex

WebGPU_Device :: struct {
	instance: wgpu.Instance,
	adapter: wgpu.Adapter,
	device: wgpu.Device,
	queue: wgpu.Queue,
}

WebGPU_Device_Open :: proc(gpu: ^WebGPU_Device) -> bool {
	return webgpu_device_open(gpu)
}

WebGPU_Device_Close :: proc(gpu: ^WebGPU_Device) {
	webgpu_device_close(gpu)
}

@(private)
webgpu_device_close :: proc(gpu: ^WebGPU_Device) {
	if gpu.queue != nil { wgpu.QueueRelease(gpu.queue) }
	if gpu.device != nil { wgpu.DeviceRelease(gpu.device) }
	if gpu.adapter != nil { wgpu.AdapterRelease(gpu.adapter) }
	if gpu.instance != nil { wgpu.InstanceRelease(gpu.instance) }
}

@(private="file")
WebGPU_Request :: struct { done: bool, adapter: wgpu.Adapter, device: wgpu.Device }

@(private="file")
webgpu_adapter_ready :: proc "c" (status: wgpu.RequestAdapterStatus, adapter: wgpu.Adapter, message: wgpu.StringView, userdata1, userdata2: rawptr) {
	request := cast(^WebGPU_Request)userdata1
	if status == .Success { request.adapter = adapter }
	request.done = true
}

@(private="file")
webgpu_device_ready :: proc "c" (status: wgpu.RequestDeviceStatus, device: wgpu.Device, message: wgpu.StringView, userdata1, userdata2: rawptr) {
	request := cast(^WebGPU_Request)userdata1
	if status == .Success { request.device = device }
	request.done = true
}

@(private="file")
webgpu_wait :: proc(instance: wgpu.Instance, done: ^bool) -> bool {
	started := time.tick_now()
	for !done^ {
		wgpu.InstanceProcessEvents(instance)
		if time.tick_since(started) > WAIT_LIMIT { return false }
		if !done^ { time.sleep(time.Millisecond) }
	}
	return true
}

@(private)
webgpu_device_open :: proc(gpu: ^WebGPU_Device) -> bool {
	gpu.instance = wgpu.CreateInstance(nil)
	if gpu.instance == nil { return false }
	// The requests outlive this call if a wait times out, so they are not on its
	// stack.
	for backend in ([2]wgpu.BackendType{PREFERRED_BACKEND, .Undefined}) {
		adapter := new(WebGPU_Request, runtime.heap_allocator())
		_ = wgpu.InstanceRequestAdapter(gpu.instance, &wgpu.RequestAdapterOptions{backendType=backend}, {
			mode=.AllowProcessEvents, callback=webgpu_adapter_ready, userdata1=adapter,
		})
		if !webgpu_wait(gpu.instance, &adapter.done) { return false }
		gpu.adapter = adapter.adapter
		free(adapter, runtime.heap_allocator())
		if gpu.adapter != nil { break }
	}
	if gpu.adapter == nil { return false }
	device := new(WebGPU_Request, runtime.heap_allocator())
	_ = wgpu.AdapterRequestDevice(gpu.adapter, &wgpu.DeviceDescriptor{}, {
		mode=.AllowProcessEvents, callback=webgpu_device_ready, userdata1=device,
	})
	if !webgpu_wait(gpu.instance, &device.done) { return false }
	gpu.device = device.device
	free(device, runtime.heap_allocator())
	if gpu.device == nil { return false }
	gpu.queue = wgpu.DeviceGetQueue(gpu.device)
	return gpu.queue != nil
}

@(private="file")
WebGPU_Map_State :: struct { done: bool, status: wgpu.MapAsyncStatus }

@(private="file")
webgpu_mapped :: proc "c" (status: wgpu.MapAsyncStatus, message: wgpu.StringView, userdata1, userdata2: rawptr) {
	state := cast(^WebGPU_Map_State)userdata1
	state.status, state.done = status, true
}

@(private)
render_webgpu :: proc(
	rt: ^alicorn.Runtime, display: alicorn.Paint_Display_List_View, width, height: u32, scale: f32, allocator: mem.Allocator,
) -> (pixels: []u8, renderer, problem: string) {
	sync.guard(&render_webgpu_mutex)
	gpu: WebGPU_Device
	defer webgpu_device_close(&gpu)
	if !webgpu_device_open(&gpu) {
		return nil, "", "no WebGPU adapter is available, so nothing can be drawn; on Linux install a Vulkan driver such as Mesa lavapipe"
	}
	compositor, created := webgpu_renderer.Compositor_Create(gpu.device, gpu.queue, FORMAT)
	if !created { return nil, "", "the WebGPU renderer could not be created" }
	defer webgpu_renderer.Compositor_Destroy(&compositor)

	texture := wgpu.DeviceCreateTexture(gpu.device, &wgpu.TextureDescriptor{
		usage={.RenderAttachment, .CopySrc}, dimension=._2D,
		size={width=width, height=height, depthOrArrayLayers=1},
		format=FORMAT, mipLevelCount=1, sampleCount=1,
	})
	if texture == nil { return nil, "", fmt.tprintf("a %dx%d target could not be created", width, height) }
	defer wgpu.TextureRelease(texture)
	view := wgpu.TextureCreateView(texture)
	if view == nil { return nil, "", "the target view could not be created" }
	defer wgpu.TextureViewRelease(view)
	row_bytes := int(width)*4
	padded_row_bytes := (row_bytes+255) & ~int(255)
	size := padded_row_bytes*int(height)
	buffer := wgpu.DeviceCreateBuffer(gpu.device, &wgpu.BufferDescriptor{size=u64(size), usage={.CopyDst, .MapRead}})
	if buffer == nil { return nil, "", "the readback buffer could not be created" }
	defer wgpu.BufferRelease(buffer)

	if result := webgpu_renderer.Compositor_Prepare(&compositor, rt, display, width, height, scale, scale); result != .Ok {
		return nil, "", fmt.tprintf("the frame could not be prepared (%v)", result)
	}
	encoder := wgpu.DeviceCreateCommandEncoder(gpu.device)
	if encoder == nil { return nil, "", "the command encoder could not be created" }
	defer wgpu.CommandEncoderRelease(encoder)
	if result := webgpu_renderer.Compositor_Encode(&compositor, rt, display, view, width, height, scale, scale, encoder, true, CLEAR); result != .Ok {
		webgpu_renderer.Compositor_Abort_Submission(&compositor)
		return nil, "", fmt.tprintf("the frame could not be drawn (%v)", result)
	}
	source := wgpu.TexelCopyTextureInfo{texture=texture, aspect=.All}
	destination := wgpu.TexelCopyBufferInfo{buffer=buffer, layout={bytesPerRow=u32(padded_row_bytes), rowsPerImage=height}}
	wgpu.CommandEncoderCopyTextureToBuffer(encoder, &source, &destination,
		&wgpu.Extent3D{width=width, height=height, depthOrArrayLayers=1})
	command := wgpu.CommandEncoderFinish(encoder)
	if command == nil {
		webgpu_renderer.Compositor_Abort_Submission(&compositor)
		return nil, "", "the command buffer could not be finished"
	}
	defer wgpu.CommandBufferRelease(command)
	wgpu.QueueSubmit(gpu.queue, {command})
	serial := webgpu_renderer.Compositor_Commit_Submission(&compositor, rt)

	state := new(WebGPU_Map_State, runtime.heap_allocator())
	wgpu.BufferMapAsync(buffer, {.Read}, 0, uint(size), {mode=.AllowProcessEvents, callback=webgpu_mapped, userdata1=state})
	_ = wgpu.DevicePoll(gpu.device, true)
	if !webgpu_wait(gpu.instance, &state.done) { return nil, "", "the frame could not be read back in time" }
	status := state.status
	free(state, runtime.heap_allocator())
	if serial != 0 { _ = webgpu_renderer.Compositor_Complete_Submission(&compositor, serial) }
	if status != .Success { return nil, "", fmt.tprintf("the frame could not be read back (%v)", status) }
	defer wgpu.BufferUnmap(buffer)
	read := wgpu.BufferGetMappedRangeSlice(buffer, 0, u8, uint(size))
	if len(read) != size { return nil, "", "the readback was short" }
	pixels = make([]u8, row_bytes*int(height), allocator)
	for y in 0..<int(height) {
		copy(pixels[y*row_bytes:][:row_bytes], read[y*padded_row_bytes:][:row_bytes])
	}
	if info, info_status := wgpu.AdapterGetInfo(gpu.adapter); info_status == .Success {
		renderer = strings.clone(fmt.tprintf("WebGPU %v, %s", info.backendType, info.device), allocator)
		wgpu.AdapterInfoFreeMembers(info)
	} else {
		renderer = strings.clone("WebGPU, unknown adapter", allocator)
	}
	return pixels, renderer, ""
}

// Render_WebGPU is the explicit offscreen WebGPU entry used by tests that
// compare both capture renderers without changing the process selection.
Render_WebGPU :: proc(
	rt: ^alicorn.Runtime, display: alicorn.Paint_Display_List_View, width, height: u32, scale: f32, allocator: mem.Allocator,
) -> (pixels: []u8, renderer, problem: string) {
	return render_webgpu(rt, display, width, height, scale, allocator)
}

}

when SDL_GPU_RENDERER {
Render_WebGPU :: proc(
	rt: ^alicorn.Runtime, display: alicorn.Paint_Display_List_View, width, height: u32, scale: f32, allocator: mem.Allocator,
) -> (pixels: []u8, renderer, problem: string) {
	return nil, "", "WebGPU capture is not compiled in an SDL_GPU override build"
}
}
