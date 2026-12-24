package alicorn

import clipboard "../host/clipboard"

// Application_Context is the running window an application callback belongs to.
// It is borrowed for that call. Do not retain it or pass it to a worker; only
// Application_Waker may cross that boundary.
Application_Context :: distinct ^Runtime

Application_Wake_Callback :: proc(data: rawptr)

// Application_Waker is a backend-neutral request to schedule the application
// thread. It stays valid through on_stop; stop and join every producer before
// returning from that callback.
Application_Waker :: struct {
	data: rawptr,
	wake: Application_Wake_Callback,
}

// Application_Host_Services is what a host can do for one window. Unsupported
// services are nil. Applications use the ui procedures rather than this record.
Application_Host_Services :: struct {
	clipboard:      clipboard.Clipboard_Service,
	clipboard_text: Clipboard_Service,
	file_drag:      File_Drag_Service,
	scheduler:      Application_Scheduler,
	windows:        Hosted_Window_Service,
	dialogs:        Hosted_Dialog_Service,
	quit:           Hosted_Quit_Service,
	rebind:         Hosted_Rebind_Service,
	waker:          Application_Waker,
}

// application_services_bind makes services reachable from a window's Runtime.
// Hosts call it; the record must outlive the Runtime.
application_services_bind :: proc(rt: ^Runtime, services: ^Application_Host_Services) {
	if rt != nil { rt.application_services = services }
}

application_services :: proc(rt: ^Runtime) -> Application_Host_Services {
	if rt == nil || rt.application_services == nil { return {} }
	return rt.application_services^
}

// Program is everything an application tells a host, apart from its state and
// window title. The same value drives ui.run, ui.open_window and testui.open.
// The zero value of every field but render is the ordinary behaviour.
Program :: struct($T: typeid) {
	render:          proc(^T, ^UI),
	render_overlays: proc(^T, ^UI),

	on_initialize:  proc(^T, Application_Context),
	on_start:       proc(^T, Application_Context),
	on_wake:        proc(^T, Application_Context),
	on_stop:        proc(^T),
	on_open_failed: proc(^T),

	on_key:            proc(^T, Application_Context, Application_Key) -> bool,
	on_text_change:    proc(^T, Application_Context, Text_Change),
	on_text_key:       proc(^T, Application_Context, Node_ID, Application_Text_Key_Event) -> bool,
	on_text_input:     proc(^T, Application_Context, Node_ID, Hosted_Text_Input_Event),
	on_pointer:        proc(^T, Application_Context, Pointer_Event, Node_ID),
	on_drag:           proc(^T, Application_Context, Drag_Event),
	on_scroll_capture: proc(^T, Application_Context, Scroll_Event, Node_ID) -> bool,
	on_scroll:         proc(^T, Application_Context, Scroll_Event),
	on_tick:           proc(^T, Application_Context),
	on_scheduled_wake: proc(^T, Application_Context, Scheduled_Wake_Class),
	on_file_drop:      proc(^T, Application_Context, string),
	on_dialog:         proc(^T, Application_Context, ^File_Dialog_Result),
	on_close_requested: proc(^T, Application_Context) -> Hosted_Close_Result,
	on_after_frame:    proc(^T, Application_Context),

	bindings:          Binding_Table,
	on_command:        proc(^T, Application_Context, Action_ID),
	menus:             []Menu,
	menu_presentation: Menu_Presentation,
	on_menu_command:   proc(^T, Application_Context, Action_ID),

	window_decorations:       Window_Decoration_Mode,
	window_chrome_height:     f32,
	window_chrome_metrics:    proc(^T, Application_Context, Window_Chrome_Metrics),
	window_chrome_layout:     proc(^T, Application_Context) -> Window_Chrome_Layout,
	window_chrome_appearance: proc(^T, Application_Context) -> Window_Chrome_Appearance,

	// The host describes the interface again after interactions and wakes. Set
	// these only when the application invalidates for itself.
	explicit_interaction_updates: bool,
	explicit_wake_updates:        bool,
}

program_interaction_update_policy :: proc(program: Program($T)) -> Interaction_Update_Policy {
	return .Explicit if program.explicit_interaction_updates else .Correct_After_Interaction
}

program_wake_update_policy :: proc(program: Program($T)) -> Wake_Update_Policy {
	return .Explicit if program.explicit_wake_updates else .Invalidate_Root
}
