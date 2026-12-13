#+build js wasm32

package ui

import "core:sys/wasm/js"
import alicorn "alicorn:runtime"
import host "alicorn:host/web"

@(private)
Browser_UI_Run :: struct {
	runner: host.Browser_WebGPU_Run,
	run_state: rawptr,
	// retire detaches the application from run_state once shutdown completes.
	// It is generic over the application type, so run stores it here.
	retire: proc(rawptr),
	shutting_down: bool,
	retired: bool,
}

@(private)
browser_ui_run: Browser_UI_Run

// run starts the shared WebGPU browser host and returns while WebGPU device
// setup continues asynchronously. The page must provide a canvas with id
// "alicorn-canvas", a textarea with id "alicorn-text-input", and an optional
// accessibility root with id "alicorn-accessibility".
//
// Unlike the native ui.run, this call does not block: main returns, and the
// session then runs from browser events until alicorn_browser_shutdown. The
// application therefore owns its lifetime explicitly:
//   - state must have program lifetime, normally a package-level variable. A
//     pointer into main's stack is rejected with a panic, because the stack
//     frame is gone before the first description.
//   - release everything the application owns in on_stop, not with a defer in
//     main, which would run before the session starts. on_stop runs exactly once
//     for a session that started, after pending clipboard requests are
//     cancelled and before the runtime is destroyed.
//   - state, the context allocator and the logger captured at this call, and
//     every callback must stay valid until on_stop returns. After it returns the
//     host never calls into the application again, and wakers retained from
//     on_start become inert.
//   - if startup fails (no adapter or device), no callback runs and on_stop does
//     not; nothing was started.
// on_services runs before on_start. Browser clipboard read/write requests use
// the Clipboard API and complete asynchronously after browser permission checks.
run :: proc(
	state: ^$T,
	render: proc(^T, ^UI),
	title: string = "Alicorn",
	width: int = 720,
	height: int = 480,
	render_overlays: proc(^T, ^UI) = nil,
	on_start: proc(^T, Application_Waker) = nil,
	on_wake: proc(^T, Application_Context) = nil,
	on_stop: proc(^T) = nil,
	smoke: bool = false,
	on_initialize: proc(^T, ^alicorn.Runtime) = nil,
	on_key: proc(^T, ^alicorn.Runtime, alicorn.Application_Key) -> bool = nil,
	on_text_change: proc(^T, ^alicorn.Runtime, alicorn.Text_Change) = nil,
	on_pointer: proc(^T, ^alicorn.Runtime, alicorn.Pointer_Event, Node_ID) = nil,
	on_text_key: proc(^T, ^alicorn.Runtime, Node_ID, alicorn.Application_Text_Key_Event) -> bool = nil,
	on_services: proc(^T, UI_Host_Services) = nil,
	on_drag: proc(^T, ^alicorn.Runtime, alicorn.Drag_Event) = nil,
	on_scroll_capture: proc(^T, ^alicorn.Runtime, alicorn.Scroll_Event, Node_ID) -> bool = nil,
	on_scroll: proc(^T, ^alicorn.Runtime, alicorn.Scroll_Event) = nil,
	on_text_input: proc(^T, ^alicorn.Runtime, Node_ID, alicorn.Hosted_Text_Input_Event) = nil,
	on_scheduled_wake: proc(^T, ^alicorn.Runtime, alicorn.Scheduled_Wake_Class) = nil,
	// Browser hosts can deliver ticks and scheduled wakes. File drops have no
	// canvas event in this slice, so on_file_drop is accepted for compile parity
	// and recorded by the browser policy without being invoked.
	on_file_drop: proc(^T, ^alicorn.Runtime, string) = nil,
	on_tick: proc(^T, ^alicorn.Runtime) = nil,
	interaction_update_policy: alicorn.Interaction_Update_Policy = .Correct_After_Interaction,
	wake_update_policy: alicorn.Wake_Update_Policy = .Invalidate_Root,
	// Native menus are not implemented in the browser host yet; these fields
	// keep the ui.run surface identical so hosted applications compile on both
	// targets. Browser acceleration and menu presentation remain TODO.
	menus: []alicorn.Menu = nil,
	menu_presentation: alicorn.Menu_Presentation = .Labels,
	on_menu_command: proc(^T, ^alicorn.Runtime, alicorn.Action_ID) = nil,
	bindings: alicorn.Binding_Table = {},
	on_command: proc(^T, ^alicorn.Runtime, alicorn.Action_ID) = nil,
	on_close_requested: proc(^T, ^alicorn.Runtime) -> alicorn.Hosted_Close_Result = nil,
	on_dialog: proc(^T, ^alicorn.Runtime, ^alicorn.File_Dialog_Result) = nil,
	// The browser host records decoration and chrome policy so hosted
	// applications keep one ui.run surface. The canvas has no native chrome
	// band; browser titlebar integration remains outside scope.
	window_decorations: alicorn.Window_Decoration_Mode = .System,
	window_chrome_height: f32 = 0,
	window_chrome_metrics: alicorn.Window_Chrome_Metrics_Proc = nil,
	window_chrome_layout: alicorn.Window_Chrome_Layout_Proc = nil,
	window_chrome_appearance: alicorn.Window_Chrome_Appearance_Proc = nil,
	on_after_frame: proc(^T, ^alicorn.Runtime) = nil,
) {
	_ = title
	_ = smoke
	_ = window_chrome_height
	_ = window_chrome_metrics
	_ = window_chrome_layout
	_ = window_chrome_appearance
	if browser_ui_run.run_state != nil || state == nil || render == nil || width <= 0 || height <= 0 {
		panic("ui.run requires one live application, a valid state pointer, and a render callback")
	}
	if browser_state_is_on_stack(rawptr(state)) {
		panic("ui.run in the browser returns before the application runs: the state must be package-level or heap storage that lives until on_stop, not a local of main")
	}
	js.set_document_title(title)
	run_state := new(Hosted_Run_State(T), allocator=context.allocator)
	if run_state == nil { panic("ui.run could not allocate persistent browser callback state") }
	run_state^ = Hosted_Run_State(T){
		app=state,
		render=render,
		render_overlays=render_overlays,
		menus=menus,
		menu_presentation=menu_presentation,
		bindings=bindings,
		on_command=on_command,
		window_decorations=window_decorations,
		interaction_update_policy=interaction_update_policy,
		wake_update_policy=wake_update_policy,
		on_initialize=on_initialize,
		on_start=on_start,
		on_wake=on_wake,
		on_stop=on_stop,
		on_key=on_key,
		on_text_change=on_text_change,
		on_text_key=on_text_key,
		on_pointer=on_pointer,
		on_services=on_services,
		on_drag=on_drag, on_scroll_capture=on_scroll_capture, on_scroll=on_scroll,
		on_text_input=on_text_input, on_scheduled_wake=on_scheduled_wake,
		on_file_drop=on_file_drop, on_tick=on_tick,
		on_after_frame=on_after_frame,
		on_menu_command=on_menu_command, on_close_requested=on_close_requested,
		on_dialog=on_dialog,
	}
	hosted := run_hosted_config(
		run_state,
		width,
		height,
		width,
		height,
		1,
		rawptr(run_state),
		run_hosted_unused_post_wake,
	)
	initialize :: proc(data: rawptr, rt: ^alicorn.Runtime) {
		app := cast(^Hosted_Run_State(T))data
		if app.on_initialize != nil { app.on_initialize(app.app, rt) }
		if !alicorn.text_engine_load_default_fonts(rt) {
			panic("Alicorn's bundled UI fonts could not be initialized in the browser")
		}
	}
	hosted.on_initialize = initialize
	retire :: proc(data: rawptr) {
		// Keep the small allocation: wakers handed to on_start point into it, and
		// a cleared run_state turns a late wake into a no-op. Dropping the
		// application pointer and every callback guarantees that nothing reaches
		// into the application once on_stop has returned.
		(cast(^Hosted_Run_State(T))data)^ = Hosted_Run_State(T){}
	}
	browser_ui_run = Browser_UI_Run{
		run_state=rawptr(run_state),
		retire=retire,
	}
	start_result := host.browser_webgpu_run_start(
		&browser_ui_run.runner,
		hosted,
		"alicorn-canvas",
		host.browser_platform_detect("alicorn-canvas"),
		rawptr(&browser_ui_run),
		browser_ui_run_wake,
		"alicorn-text-input",
		"alicorn-accessibility",
	)
	if start_result != .Ok {
		// Instance/surface creation failures are reported through the same
		// browser status channel as asynchronous adapter/device failures.
		if start_result == .Resource_Failure { return }
		panic("ui.run could not start the browser WebGPU host")
	}
	// TODO(issue 211): the browser host has no file-dialog or quit service in
	// this slice. UI_Host_Services.dialogs stays empty so ui_dialog_show_file
	// reports false; add a <input type=file> bridge when browser dialogs are in
	// scope. on_close_requested is also not delivered because the page owns the
	// unload lifecycle.
	run_state.host_services = UI_Host_Services{
		clipboard=host.browser_webgpu_run_clipboard_service(&browser_ui_run.runner),
	}
}

@(private)
browser_ui_run_wake :: proc(_data: rawptr) {
	js.evaluate("window.__alicornDemandScheduler?.wake();")
}

@(private)
browser_ui_run_finish_shutdown :: proc() -> bool {
	if browser_ui_run.retired { return true }
	if !host.browser_webgpu_run_destroy(&browser_ui_run.runner) { return false }
	// The runtime and on_stop are done. Sever the application from the retained
	// callback state before reporting completion.
	if browser_ui_run.retire != nil && browser_ui_run.run_state != nil {
		browser_ui_run.retire(browser_ui_run.run_state)
	}
	browser_ui_run.retired = true
	return true
}

// The browser links wasm stack-first, so the shadow stack occupies the lowest
// linear memory and ends at __global_base; globals, the heap, and everything
// else live above it.
foreign {
	@(link_name="__global_base")
	browser_global_base: u8
}

// browser_state_is_on_stack reports whether a pointer lies in the shadow stack.
// It engages only when a local of this procedure itself is below the base, so a
// toolchain that lays memory out differently falls back to no check rather than
// rejecting valid state.
@(private)
browser_state_is_on_stack :: proc(state: rawptr) -> bool {
	probe: u8
	stack_top := uintptr(&browser_global_base)
	if uintptr(&probe) >= stack_top { return false }
	return uintptr(state) < stack_top
}

// alicorn_browser_frame is called by the host page's one-shot frame scheduler.
// It returns true only when another frame is required for active runtime work.
@(export)
alicorn_browser_frame :: proc(now_ns: u64) -> bool {
	if browser_ui_run.run_state == nil { return false }
	if browser_ui_run.shutting_down {
		_ = browser_ui_run_finish_shutdown()
		return false
	}
	status := host.browser_webgpu_run_status(&browser_ui_run.runner)
	if status == .Recovery_Draining || status == .Recovery_Waiting {
		return host.browser_webgpu_run_recovery_step(&browser_ui_run.runner, now_ns)
	}
	if status != .Ready { return false }
	step := host.browser_webgpu_run_step(&browser_ui_run.runner, now_ns)
	return step.status == .Ok && step.has_more_work
}

@(export)
alicorn_browser_next_wake_ns :: proc() -> u64 {
	return host.browser_webgpu_run_next_wake_ns(&browser_ui_run.runner)
}

// 0 = initializing, 1 = ready, 2 = non-recoverable/intentional device loss,
// 3 = shutdown pending, 4 = recovering, -1 = initialization failure,
// -2 = shutdown complete, -3 = bounded recovery exhausted.
@(export)
alicorn_browser_status :: proc() -> i32 {
	switch host.browser_webgpu_run_status(&browser_ui_run.runner) {
	case .Ready:
		return 1
	case .Device_Lost:
		return 2
	case .Recovery_Draining, .Recovery_Waiting, .Recovery_Adapter_Pending, .Recovery_Device_Pending:
		return 4
	case .Recovery_Failed:
		return -3
	case .Failed:
		return -1
	case .Destroying:
		return 3
	case .Destroyed:
		return -2
	case .Uninitialized, .Adapter_Pending, .Device_Pending:
		return 0
	}
	return 0
}

@(export)
alicorn_browser_failure_code :: proc() -> i32 {
	return i32(host.browser_webgpu_run_failure(&browser_ui_run.runner))
}

@(export)
alicorn_browser_resize :: proc() -> i32 {
	result := host.browser_webgpu_run_resize(&browser_ui_run.runner)
	return i32(result)
}

// alicorn_browser_appearance receives the user's browser preferences from the
// host script, so a page needs no script of its own for them. It returns true
// when another frame is needed. See host.browser_appearance_observation for the
// argument encoding.
@(export)
alicorn_browser_appearance :: proc(color_scheme, known, values: u32, text_scale: f32) -> bool {
	return host.browser_webgpu_run_set_appearance(
		&browser_ui_run.runner,
		host.browser_appearance_observation(color_scheme, known, values, text_scale),
	)
}

@(export)
alicorn_browser_clipboard_read_buffer :: proc(token: u32, byte_length: u32) -> u32 {
	return host.browser_webgpu_run_clipboard_read_buffer(&browser_ui_run.runner, token, byte_length)
}

@(export)
alicorn_browser_clipboard_complete :: proc(token: u32, result_code: u32, byte_length: u32) {
	host.browser_webgpu_run_clipboard_complete(&browser_ui_run.runner, token, result_code, byte_length)
}

// Shutdown can return false while initialization callbacks or submitted GPU
// frames remain pending. The scheduler will retry after the host wakes it.
@(export)
alicorn_browser_shutdown :: proc() -> bool {
	if browser_ui_run.run_state == nil { return true }
	browser_ui_run.shutting_down = true
	return browser_ui_run_finish_shutdown()
}
