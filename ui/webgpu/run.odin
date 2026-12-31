#+build !js

package ui_webgpu

import alicorn "alicorn:runtime"
import host "alicorn:host/sdl3"
import ui "alicorn:ui"

// Package ui_webgpu is kept as a compatibility alias for the former opt-in
// native WebGPU entry point. Native ui.run now uses the shared SDL3/WebGPU host
// by default, so new applications import alicorn:ui alone.
//
// The callback vocabulary and arguments are unchanged. webgpu.run forwards to
// ui.run, so -define:ALICORN_RENDERER=sdl_gpu or ui.run_sdl_gpu selects the
// reference SDL_GPU host explicitly. On native builds run returns .Ok when the
// application closes, and .Device_Lost when the GPU was lost and could not be
// replaced. on_stop has run by then and the application's state is untouched,
// so the caller can save it, report it, or call run again. Every other failure,
// and any failure of a smoke run, panics.
run :: proc{run_render, run_program}

run_render :: proc(
	state: ^$T,
	render: proc(^T, ^ui.UI),
	title: string = "Alicorn WebGPU",
	width: int = 720,
	height: int = 480,
	smoke: bool = false,
	webgpu_memory: alicorn.WebGPU_Memory_Config = {},
) -> host.SDL3_WebGPU_Run_Result {
	return ui.run(state, alicorn.Program(T){render=render}, title, width, height, smoke, webgpu_memory)
}

run_program :: proc(
	state: ^$T,
	program: alicorn.Program(T),
	title: string = "Alicorn WebGPU",
	width: int = 720,
	height: int = 480,
	smoke: bool = false,
	webgpu_memory: alicorn.WebGPU_Memory_Config = {},
) -> host.SDL3_WebGPU_Run_Result {
	return ui.run(state, program, title, width, height, smoke, webgpu_memory)
}
