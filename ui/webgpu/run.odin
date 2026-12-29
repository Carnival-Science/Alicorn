#+build !js

package ui_webgpu

import "core:fmt"
import alicorn "alicorn:runtime"
import ui "alicorn:ui"
import sdl3_clipboard "alicorn:host/sdl3/clipboard"
import host "alicorn:host/sdl3"
import host_fonts "alicorn:host/fonts"

// run is the opt-in native WebGPU entry point for dogfooding the shared
// WebGPU renderer through SDL3. It keeps the ui.run callback vocabulary but
// uses the reference native host's description contract: `render` opens and
// closes the application's own root (no implicit host root column), and
// `render_overlays` describes a top-level layer after that root. `on_after_frame`
// runs after end_frame of the same description pass and before presentation.
// It lives in its own package so SDL_GPU-only consumers of alicorn:ui
// do not compile the WebGPU host or require wgpu-native at build time.
//
// Host services are bound before on_initialize and reached through the ui
// procedures. The WebGPU host supports one independently retained secondary
// window through ui.open_window, native AccessKit adapters on Windows/macOS, and
// shared native menus through the menus/menu_presentation arguments (Windows
// system menu bar and macOS NSMenu; browser menus remain TODO). Integrated
// titlebars are ported for Windows/macOS through host/sdl3; the browser host
// records decoration policy only.
//
// run returns .Ok when the application closes, and .Device_Lost when the GPU was
// lost and could not be replaced. on_stop has run by then and the application's
// state is untouched, so the caller can save it, report it, or call run again.
// Every other failure, and any failure of a smoke run, panics.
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
	return run_program(state, alicorn.Program(T){render=render}, title, width, height, smoke, webgpu_memory)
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
	run_state := ui.Hosted_Run_State(T){app=state, program=program}
	clipboard_backend := sdl3_clipboard.UI_Clipboard_Backend{service=sdl3_clipboard.SDL3ClipboardService()}
	run_state.host_services.clipboard = sdl3_clipboard.UI_Clipboard_Service(&clipboard_backend)
	hosted := ui.run_hosted_config(
		&run_state,
		width,
		height,
		width,
		height,
		1,
		rawptr(&run_state),
		webgpu_unused_post_wake,
	)
	hosted.webgpu_memory = webgpu_memory
	// Load the canonical desktop font stack after the app has had a chance to
	// register custom faces: bundled defaults, then the bounded DirectWrite /
	// script fallbacks. The SDL_GPU reference host calls the same function, so
	// both backends resolve every codepoint against an identical stack. The
	// host will overwrite the placeholder SDL wake callback.
	initialize :: proc(data: rawptr, rt: ^alicorn.Runtime) {
		state := cast(^ui.Hosted_Run_State(T))data
		ui.run_window_bind(state, rt)
		if state.on_initialize != nil { state.on_initialize(state.app, ui.Application_Context(rt)) }
		if !host_fonts.load_default_fonts(rt) {
			fmt.panicf("Alicorn's bundled UI fonts could not be initialized")
		}
	}
	hosted.on_initialize = initialize
	result := host.sdl3_webgpu_run(hosted, title, width, height, smoke)
	if result != .Ok && (result != .Device_Lost || smoke) {
		fmt.panicf("native SDL3/WebGPU application exited with %v", result)
	}
	return result
}

@(private)
webgpu_unused_post_wake :: proc(_data: rawptr) -> bool {
	// The native coordinator replaces this callback with an SDL user event.
	return true
}
