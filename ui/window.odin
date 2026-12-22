package ui

import "core:mem"
import alicorn "alicorn:runtime"

// window_open asks the host for a secondary window described the way ui.run
// describes the primary one: a typed state pointer, a render procedure and the
// same callbacks. The window's description sits under its own root, so render
// describes content only, and every callback receives the window's state and
// runtime, never the primary window's.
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
// state must stay valid until then. Alicorn's own record of the window is
// allocated from allocator and released after that call returns.
//
// ui_window_close, ui_window_set_title and ui_window_set_always_on_top act on
// the open window.
window_open :: proc(
	service: UI_Window_Service,
	state: ^$T,
	render: proc(^T, ^UI),
	title: string = "Alicorn",
	width: int = 640,
	height: int = 480,
	always_on_top: bool = false,
	render_overlays: proc(^T, ^UI) = nil,
	on_start: proc(^T, Application_Waker) = nil,
	on_wake: proc(^T, Application_Context) = nil,
	on_stop: proc(^T) = nil,
	on_open_failed: proc(^T) = nil,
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
	on_file_drop: proc(^T, ^alicorn.Runtime, string) = nil,
	on_tick: proc(^T, ^alicorn.Runtime) = nil,
	interaction_update_policy: alicorn.Interaction_Update_Policy = .Correct_After_Interaction,
	wake_update_policy: alicorn.Wake_Update_Policy = .Invalidate_Root,
	menus: []alicorn.Menu = nil,
	menu_presentation: alicorn.Menu_Presentation = .Labels,
	on_menu_command: proc(^T, ^alicorn.Runtime, alicorn.Action_ID) = nil,
	bindings: alicorn.Binding_Table = {},
	on_command: proc(^T, ^alicorn.Runtime, alicorn.Action_ID) = nil,
	on_close_requested: proc(^T, ^alicorn.Runtime) -> alicorn.Hosted_Close_Result = nil,
	on_dialog: proc(^T, ^alicorn.Runtime, ^alicorn.File_Dialog_Result) = nil,
	window_decorations: alicorn.Window_Decoration_Mode = .System,
	window_chrome_height: f32 = 0,
	window_chrome_metrics: alicorn.Window_Chrome_Metrics_Proc = nil,
	window_chrome_layout: alicorn.Window_Chrome_Layout_Proc = nil,
	window_chrome_appearance: alicorn.Window_Chrome_Appearance_Proc = nil,
	on_after_frame: proc(^T, ^alicorn.Runtime) = nil,
	allocator := context.allocator,
) -> bool {
	if service.open == nil || state == nil || render == nil { return false }
	window, allocation_error := new(Window_State(T), allocator)
	if allocation_error != nil { return false }
	window.allocator = allocator
	window.on_open_failed = on_open_failed
	window.run = Hosted_Run_State(T){
		app=state, render=render, render_overlays=render_overlays,
		menus=menus, menu_presentation=menu_presentation,
		bindings=bindings, on_command=on_command,
		window_decorations=window_decorations,
		window_chrome_height=window_chrome_height,
		window_chrome_metrics=window_chrome_metrics,
		window_chrome_layout=window_chrome_layout,
		window_chrome_appearance=window_chrome_appearance,
		interaction_update_policy=interaction_update_policy,
		wake_update_policy=wake_update_policy,
		on_initialize=on_initialize, on_start=on_start, on_wake=on_wake, on_stop=on_stop,
		on_key=on_key, on_text_change=on_text_change, on_pointer=on_pointer,
		on_text_key=on_text_key,
		on_services=on_services,
		on_drag=on_drag, on_scroll_capture=on_scroll_capture, on_scroll=on_scroll,
		on_text_input=on_text_input, on_scheduled_wake=on_scheduled_wake,
		on_file_drop=on_file_drop, on_tick=on_tick,
		on_after_frame=on_after_frame,
		on_menu_command=on_menu_command, on_close_requested=on_close_requested,
		on_dialog=on_dialog,
	}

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
		if window.on_open_failed != nil { window.on_open_failed(window.run.app) }
		free(window, window.allocator)
	}

	// The shared adapter reads its state through the same pointer, so run is
	// the first field of Window_State.
	config := run_hosted_callbacks(&window.run)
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
	on_open_failed: proc(^T),
	adapter_services: alicorn.Hosted_Host_Services_Proc,
	adapter_stop: alicorn.Hosted_Stop_Proc,
	clipboard: Window_Clipboard_Backend,
}
