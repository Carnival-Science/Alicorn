package testui

import alicorn "alicorn:runtime"

// open runs the same render procedure or Program the application gives ui.run,
// on the same host code, with no window. headless.odin says what is replaced.
open :: proc{open_render, open_program}

open_render :: proc(
	state: ^$T,
	render: proc(^T, ^alicorn.UI),
	width: int = 720,
	height: int = 480,
	scale: f32 = 1,
	allocator := context.allocator,
	check_stale := CHECK_STALE_DEFAULT,
	// Overlays and setup for a render procedure used on its own. An
	// application with a Program passes that instead.
	render_overlays: proc(^T, ^alicorn.UI) = nil,
	initialize: Application_Initialize_Proc = nil,
	check_overflow := CHECK_OVERFLOW_DEFAULT,
) -> (handle: Test_Handle(T), status: Status) {
	return open_headless(state, alicorn.Program(T){render=render, render_overlays=render_overlays},
		width, height, scale, allocator, check_stale, check_overflow, initialize)
}

// open_program borrows state until close. on_initialize and on_start run before
// the first description and on_stop runs from close. Everything the Program
// registers is delivered: see events.odin for menus, file dialogs, close
// requests, windows and dropped files, wake for worker results and advance_time
// for timers.
open_program :: proc(
	state: ^$T,
	program: alicorn.Program(T),
	width: int = 720,
	height: int = 480,
	scale: f32 = 1,
	allocator := context.allocator,
	check_stale := CHECK_STALE_DEFAULT,
	check_overflow := CHECK_OVERFLOW_DEFAULT,
) -> (handle: Test_Handle(T), status: Status) {
	return open_headless(state, program, width, height, scale, allocator, check_stale, check_overflow, nil)
}

@(private)
open_headless :: proc(
	state: ^$T,
	program: alicorn.Program(T),
	width, height: int,
	scale: f32,
	allocator := context.allocator,
	check_stale: bool,
	check_overflow: bool,
	initialize: Application_Initialize_Proc,
) -> (handle: Test_Handle(T), status: Status) {
	if state == nil || program.render == nil { return {}, .Invalid_Application }
	if width <= 0 || height <= 0 || scale <= 0 || !alicorn.number_is_finite(scale) { return {}, .Invalid_Viewport }
	app := new(Headless_App, allocator)
	run := new(alicorn.Hosted_Run_State(T), allocator)
	if app == nil || run == nil { return {}, .Allocation_Failed }
	app.allocator, app.check_stale, app.check_overflow = allocator, check_stale, check_overflow
	app.handles = make([dynamic]rawptr, allocator)
	run^ = {app=state, program=program}
	run.host_services.clipboard = headless_clipboard_service(app)
	app.primary = headless_window_make(app, "")
	handle.state = state
	handle.program_state = rawptr(run)
	status = headless_window_start(app.primary, alicorn.run_hosted_callbacks(run), width, height, scale)
	headless_handle_init(&handle, app.primary, width, height)
	handle.check_stale = check_stale
	handle.check_overflow = check_overflow
	if status != .Ok {
		close(&handle)
		return {}, status
	}
	if initialize != nil { initialize(rawptr(state), handle.runtime) }
	headless_activate(app, app.primary)
	status = run_descriptions(&handle, .Initial_Description,
		stats_before=alicorn.frame_stats_snapshot(handle.runtime),
		trace_sequence_before=alicorn.trace_sequence(handle.runtime),
		semantic_revision_before=alicorn.semantic_revision(handle.runtime))
	return handle, status
}

@(private)
headless_handle_init :: proc(handle: ^Test_Handle($T), window: ^Headless_Window, width, height: int) {
	handle.allocator = window.app.allocator
	handle.window = window
	handle.runtime = window.runtime
	handle.viewport_width, handle.viewport_height = width, height
	handle.scale = window.config.dpi_scale
	handle.bindings = window.config.bindings
	handle.generation = handle_generation_next()
}

// handle_sync catches a handle up with turns that other windows ran, and
// reports whether its window is still open.
@(private)
handle_sync :: proc(handle: ^Test_Handle($T)) -> bool {
	if handle == nil || handle.runtime == nil { return false }
	if handle.window != nil {
		handle.now_ns = handle.window.app.now_ns
		handle.description_epoch = handle.window.description_epoch
	}
	return true
}

@(private)
handle_strings_destroy :: proc(handle: ^Test_Handle($T)) {
	if len(handle.hard_error_text) > 0 { delete(handle.hard_error_text, handle.allocator) }
	if len(handle.stale_text) > 0 { delete(handle.stale_text, handle.allocator) }
	if len(handle.overflow_text) > 0 { delete(handle.overflow_text, handle.allocator) }
	handle.hard_error_text, handle.stale_text, handle.overflow_text = "", "", ""
}

// presentation is what a host would draw for this window now, in paint order.
// It is borrowed until the next turn. alicorn:testui/capture turns it into an
// image. open_host handles have no window and give the runtime's own list.
presentation :: proc(handle: ^Test_Handle($T)) -> (display: alicorn.Paint_Display_List_View, ok: bool) {
	if !handle_sync(handle) { return }
	if handle.window == nil { return alicorn.paint_display_list(handle.runtime) }
	status: alicorn.Hosted_Runtime_Status
	display, status = alicorn.hosted_runtime_presentation_list(&handle.window.hosted, handle.allocator)
	return display, status == .Ok
}
