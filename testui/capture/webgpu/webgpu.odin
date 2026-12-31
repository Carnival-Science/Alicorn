#+build !js
// Package capture_webgpu is a compatibility shim. alicorn:testui/capture now
// draws with the shared WebGPU compositor by default, so use() does nothing and
// existing calls keep compiling and capturing what the window shows.
//
// New code should import alicorn:testui/capture alone. To select the reference
// SDL_GPU renderer for a comparison, import alicorn:testui/capture/sdl_gpu and
// call its use().
package capture_webgpu

import "alicorn:testui/capture"

use :: proc() {}

// The explicit WebGPU device helpers used by graph/canvas upload tests live in
// the capture package now that WebGPU is the default capture renderer.
Device :: capture.WebGPU_Device

device_open :: proc(gpu: ^Device) -> bool { return capture.WebGPU_Device_Open(gpu) }
device_close :: proc(gpu: ^Device) { capture.WebGPU_Device_Close(gpu) }
