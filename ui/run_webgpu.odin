#+build !js
package ui

import "core:fmt"
import alicorn "alicorn:runtime"
import host_fonts "alicorn:host/fonts"
import host "alicorn:host/sdl3"
import sdl3_clipboard "alicorn:host/sdl3/clipboard"

// The default native ui.run host is the shared SDL3/WebGPU host. Its code is
// compiled away when the explicit ALICORN_RENDERER=sdl_gpu define is selected,
// so an SDL_GPU-only build does not reference or link wgpu-native.
when !SDL_GPU_RENDERER {
	@(private)
	run_program_webgpu :: proc(
		state: ^$T,
		program: alicorn.Program(T),
		title: string,
		width: int,
		height: int,
		smoke: bool,
		webgpu_memory: alicorn.WebGPU_Memory_Config,
	) -> host.SDL3_WebGPU_Run_Result {
		run_state := Hosted_Run_State(T){app=state, program=program}
		clipboard_backend := sdl3_clipboard.UI_Clipboard_Backend{service=sdl3_clipboard.SDL3ClipboardService()}
		run_state.host_services.clipboard = sdl3_clipboard.UI_Clipboard_Service(&clipboard_backend)
		hosted := run_hosted_config(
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
		// Load the canonical desktop font stack after the app has had a chance
		// to register custom faces: bundled defaults, then the bounded
		// DirectWrite / script fallbacks. The SDL_GPU reference host calls the
		// same function, so both renderers resolve every codepoint against an
		// identical stack. The host overwrites the placeholder SDL wake callback.
		initialize :: proc(data: rawptr, rt: ^alicorn.Runtime) {
			state := cast(^Hosted_Run_State(T))data
			run_window_bind(state, rt)
			if state.on_initialize != nil {
				state.on_initialize(state.app, Application_Context(rt))
			}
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
}
