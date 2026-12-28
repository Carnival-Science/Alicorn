#+build !js

package ui_webgpu

import alicorn "alicorn:runtime"
import ui "alicorn:ui"

// Package ui_webgpu is kept as a compatibility alias for the former opt-in
// native WebGPU entry point. Native ui.run now uses the shared SDL3/WebGPU host
// by default, so new applications import alicorn:ui alone.
//
// The callback vocabulary and arguments are unchanged. webgpu.run forwards to
// ui.run; build with -define:ALICORN_RENDERER=sdl_gpu or call ui.run_sdl_gpu
// to select the reference SDL_GPU host explicitly.
run :: proc{run_render, run_program}

run_render :: proc(
	state: ^$T,
	render: proc(^T, ^ui.UI),
	title: string = "Alicorn WebGPU",
	width: int = 720,
	height: int = 480,
	smoke: bool = false,
	webgpu_memory: alicorn.WebGPU_Memory_Config = {},
) {
	ui.run(state, alicorn.Program(T){render=render}, title, width, height, smoke, webgpu_memory)
}

run_program :: proc(
	state: ^$T,
	program: alicorn.Program(T),
	title: string = "Alicorn WebGPU",
	width: int = 720,
	height: int = 480,
	smoke: bool = false,
	webgpu_memory: alicorn.WebGPU_Memory_Config = {},
) {
	ui.run(state, program, title, width, height, smoke, webgpu_memory)
}
