#+build !js
package capture

// ALICORN_RENDERER selects the renderer capture draws with by default, matching
// the native host selection:
//
//   -define:ALICORN_RENDERER=webgpu   (default) WebGPU offscreen compositor
//   -define:ALICORN_RENDERER=sdl_gpu  (explicit development override) SDL_GPU
//
// The WebGPU capture compositor is compiled only for the WebGPU build, so an
// SDL_GPU capture build links no wgpu-native runtime.
RENDERER :: #config(ALICORN_RENDERER, "webgpu")
SDL_GPU_RENDERER :: RENDERER == "sdl_gpu" || RENDERER == "sdl-gpu" || RENDERER == "SDL_GPU" || RENDERER == "SDL-GPU" || RENDERER == "sdlgpu"
