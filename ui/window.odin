package ui

import "core:mem"
import alicorn "alicorn:runtime"

// open_window opens a secondary window described the way ui.run describes the
// primary one: a typed state pointer and a render procedure or Program. Every
// callback receives this window's state and context, never the primary one's.
//
// It returns false when the host has no window service or refuses the request
// (a secondary window already exists); no callback runs then and state still
// belongs to the caller. True means the request was accepted, and exactly one
// of these follows:
//
//   - on_stop, after callbacks ran and the window is closing;
//   - on_open_failed, when the window never started. This includes closing it
//     before the host created it.
//
// Either one is the last call made with state, so it is the place to free it.
// ui.close_window, ui.set_window_title and ui.set_window_always_on_top act on
// the open window, from either window.
open_window :: proc{
	open_window_render_ui, open_window_program_ui,
	open_window_render, open_window_program,
}

open_window_render_ui :: proc(
	ctx: ^UI,
	state: ^$T,
	render: proc(^T, ^UI),
	title: string = "Alicorn",
	width: int = 640,
	height: int = 480,
	always_on_top: bool = false,
	allocator := context.allocator,
) -> bool {
	return open_window_program(window_of(ctx), state, alicorn.Program(T){render=render}, title, width, height, always_on_top, allocator)
}

open_window_program_ui :: proc(
	ctx: ^UI,
	state: ^$T,
	program: alicorn.Program(T),
	title: string = "Alicorn",
	width: int = 640,
	height: int = 480,
	always_on_top: bool = false,
	allocator := context.allocator,
) -> bool {
	return open_window_program(window_of(ctx), state, program, title, width, height, always_on_top, allocator)
}

open_window_render :: proc(
	owner: Application_Context,
	state: ^$T,
	render: proc(^T, ^UI),
	title: string = "Alicorn",
	width: int = 640,
	height: int = 480,
	always_on_top: bool = false,
	allocator := context.allocator,
) -> bool {
	return open_window_program(owner, state, alicorn.Program(T){render=render}, title, width, height, always_on_top, allocator)
}

open_window_program :: proc(
	owner: Application_Context,
	state: ^$T,
	program: alicorn.Program(T),
	title: string = "Alicorn",
	width: int = 640,
	height: int = 480,
	always_on_top: bool = false,
	allocator := context.allocator,
) -> bool {
	service := services_of(owner).windows
	if service.open == nil || state == nil || program.render == nil { return false }
	window, allocation_error := new(Window_State(T), allocator)
	if allocation_error != nil { return false }
	window.allocator = allocator
	window.run = Hosted_Run_State(T){app=state, program=program}

	services :: proc(data: rawptr, services: alicorn.Hosted_Host_Services) {
		window := cast(^Window_State(T))data
		window.adapter_services(data, services)
		window_bind_clipboard(&window.clipboard, &window.run.host_services, services)
	}
	stop :: proc(data: rawptr) {
		window := cast(^Window_State(T))data
		if window.adapter_stop != nil { window.adapter_stop(data) }
		free(window, window.allocator)
	}
	open_failed :: proc(data: rawptr) {
		window := cast(^Window_State(T))data
		if window.run.on_open_failed != nil { window.run.on_open_failed(window.run.app) }
		free(window, window.allocator)
	}

	// The shared adapter reads its state through the same pointer, so run is
	// the first field of Window_State.
	config := alicorn.run_hosted_callbacks(&window.run)
	window.adapter_services = config.on_host_services
	window.adapter_stop = config.on_stop
	config.on_host_services = services
	// Installed even without an application on_stop: it releases the window.
	config.on_stop = stop
	if !alicorn.hosted_window_open(service, alicorn.Hosted_Window_Description{
		title=title,
		width=width,
		height=height,
		always_on_top=always_on_top,
		config=config,
		on_open_failed=open_failed,
	}) {
		free(window, allocator)
		return false
	}
	return true
}

// Window_State owns what one typed secondary window needs while it is open.
@(private)
Window_State :: struct($T: typeid) {
	// run must stay first: the hosted adapter casts the config's state pointer
	// to ^Hosted_Run_State(T).
	run: Hosted_Run_State(T),
	allocator: mem.Allocator,
	adapter_services: alicorn.Hosted_Host_Services_Proc,
	adapter_stop: alicorn.Hosted_Stop_Proc,
	clipboard: Window_Clipboard_Backend,
}
