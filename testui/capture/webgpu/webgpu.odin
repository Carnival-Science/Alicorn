#+build !js
// Package capture_webgpu is a compatibility shim. alicorn:testui/capture now
// draws with the shared WebGPU compositor by default, so use() does nothing and
// existing calls keep compiling and capturing what the window shows.
//
// New code should import alicorn:testui/capture alone. To select the reference
// SDL_GPU renderer for a comparison, import alicorn:testui/capture/sdl_gpu and
// call its use().
package capture_webgpu

use :: proc() {}
