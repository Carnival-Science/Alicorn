package ui

import clipboard "alicorn:host/clipboard"
import alicorn "alicorn:runtime"

UI_File_Dialog_Request :: alicorn.File_Dialog_Request
UI_File_Dialog_Kind :: alicorn.File_Dialog_Kind
UI_Dialog_Filter :: alicorn.Dialog_Filter
UI_Dialog_ID :: alicorn.Dialog_ID
UI_Dialog_Status :: alicorn.Dialog_Status
UI_File_Dialog_Result :: alicorn.File_Dialog_Result
UI_Scheduled_Wake_Class :: alicorn.Scheduled_Wake_Class
Scheduled_Wake_Class :: alicorn.Scheduled_Wake_Class
UI_Scheduler_Stats :: alicorn.Application_Scheduler_Stats
UI_Clipboard_Request_ID :: clipboard.Clipboard_Request_ID
UI_Clipboard_Result :: clipboard.Clipboard_Result
UI_Clipboard_Completion_Proc :: clipboard.Clipboard_Completion_Proc

// window_of is the window a description belongs to. Host requests below accept
// either the description context or a callback's window.
window_of :: proc(ctx: ^UI) -> Application_Context {
	return Application_Context(ctx.runtime) if ctx != nil else nil
}

// runtime_of is the explicit door to the advanced alicorn:runtime layer.
runtime_of :: proc{runtime_of_ui, runtime_of_window}
runtime_of_ui :: proc(ctx: ^UI) -> ^Runtime { return ctx.runtime if ctx != nil else nil }
runtime_of_window :: proc(window: Application_Context) -> ^Runtime { return (^Runtime)(window) }

@(private)
services_of :: proc(window: Application_Context) -> alicorn.Application_Host_Services {
	return alicorn.application_services((^Runtime)(window))
}

// waker returns the handle a worker may keep. It is usable from on_start to
// on_stop.
waker :: proc(window: Application_Context) -> Application_Waker { return services_of(window).waker }

quit :: proc{quit_ui, quit_window}
quit_ui :: proc(ctx: ^UI) { quit_window(window_of(ctx)) }
// quit_window also completes a close that on_close_requested deferred.
quit_window :: proc(window: Application_Context) { alicorn.hosted_quit_request(services_of(window).quit) }

// rebind_shortcuts applies an in-place shortcut remap.
rebind_shortcuts :: proc{rebind_shortcuts_ui, rebind_shortcuts_window}
rebind_shortcuts_ui :: proc(ctx: ^UI) { rebind_shortcuts_window(window_of(ctx)) }
rebind_shortcuts_window :: proc(window: Application_Context) { alicorn.hosted_rebind_request(services_of(window).rebind) }

// open_file_dialog submits one asynchronous request. The result arrives through
// the Program's on_dialog. It returns false without a dialog backend.
open_file_dialog :: proc{open_file_dialog_ui, open_file_dialog_window}
open_file_dialog_ui :: proc(ctx: ^UI, request: UI_File_Dialog_Request) -> bool { return open_file_dialog_window(window_of(ctx), request) }
open_file_dialog_window :: proc(window: Application_Context, request: UI_File_Dialog_Request) -> bool {
	return alicorn.hosted_dialog_show_file(services_of(window).dialogs, request)
}

close_window :: proc{close_window_ui, close_window_window}
close_window_ui :: proc(ctx: ^UI) { close_window_window(window_of(ctx)) }
close_window_window :: proc(window: Application_Context) { alicorn.hosted_window_close(services_of(window).windows) }

set_window_title :: proc{set_window_title_ui, set_window_title_window}
set_window_title_ui :: proc(ctx: ^UI, title: string) -> bool { return set_window_title_window(window_of(ctx), title) }
set_window_title_window :: proc(window: Application_Context, title: string) -> bool {
	service := services_of(window).windows
	return service.set_title != nil && service.set_title(service.data, title)
}

set_window_always_on_top :: proc{set_window_always_on_top_ui, set_window_always_on_top_window}
set_window_always_on_top_ui :: proc(ctx: ^UI, value: bool) -> bool { return set_window_always_on_top_window(window_of(ctx), value) }
set_window_always_on_top_window :: proc(window: Application_Context, value: bool) -> bool {
	service := services_of(window).windows
	return service.set_always_on_top != nil && service.set_always_on_top(service.data, value)
}

// set_primary_window_always_on_top keeps the application's own window above
// others. False means nothing changed, because the host cannot do it or the
// system refused. The browser host cannot.
set_primary_window_always_on_top :: proc{set_primary_window_always_on_top_ui, set_primary_window_always_on_top_window}
set_primary_window_always_on_top_ui :: proc(ctx: ^UI, value: bool) -> bool { return set_primary_window_always_on_top_window(window_of(ctx), value) }
set_primary_window_always_on_top_window :: proc(window: Application_Context, value: bool) -> bool {
	return alicorn.hosted_window_set_primary_always_on_top(services_of(window).windows, value)
}

// clipboard_get and clipboard_set are the synchronous native clipboard. Browser
// windows have none; use clipboard_read and clipboard_write there.
clipboard_get :: proc{clipboard_get_ui, clipboard_get_window}
clipboard_get_ui :: proc(ctx: ^UI, allocator := context.allocator) -> (string, bool) { return clipboard_get_window(window_of(ctx), allocator) }
clipboard_get_window :: proc(window: Application_Context, allocator := context.allocator) -> (string, bool) {
	service := services_of(window).clipboard_text
	if service.get_text == nil { return "", false }
	return service.get_text(service.data, allocator)
}

clipboard_set :: proc{clipboard_set_ui, clipboard_set_window}
clipboard_set_ui :: proc(ctx: ^UI, text: string) -> bool { return clipboard_set_window(window_of(ctx), text) }
clipboard_set_window :: proc(window: Application_Context, text: string) -> bool {
	service := services_of(window).clipboard_text
	return service.set_text != nil && service.set_text(service.data, text)
}

clipboard_read :: proc{clipboard_read_ui, clipboard_read_window}
clipboard_read_ui :: proc(ctx: ^UI, id: UI_Clipboard_Request_ID, state: rawptr, completion: UI_Clipboard_Completion_Proc) -> bool {
	return clipboard_read_window(window_of(ctx), id, state, completion)
}
clipboard_read_window :: proc(window: Application_Context, id: UI_Clipboard_Request_ID, state: rawptr, completion: UI_Clipboard_Completion_Proc) -> bool {
	service := services_of(window).clipboard
	return service.read_text != nil && service.read_text(service.data, id, state, completion)
}

clipboard_write :: proc{clipboard_write_ui, clipboard_write_window}
clipboard_write_ui :: proc(ctx: ^UI, id: UI_Clipboard_Request_ID, text: string, state: rawptr, completion: UI_Clipboard_Completion_Proc) -> bool {
	return clipboard_write_window(window_of(ctx), id, text, state, completion)
}
clipboard_write_window :: proc(window: Application_Context, id: UI_Clipboard_Request_ID, text: string, state: rawptr, completion: UI_Clipboard_Completion_Proc) -> bool {
	service := services_of(window).clipboard
	return service.write_text != nil && service.write_text(service.data, id, text, state, completion)
}

start_file_drag :: proc{start_file_drag_ui, start_file_drag_window}
start_file_drag_ui :: proc(ctx: ^UI, path: string) -> bool { return start_file_drag_window(window_of(ctx), path) }
start_file_drag_window :: proc(window: Application_Context, path: string) -> bool {
	service := services_of(window).file_drag
	return alicorn.application_file_drag_start(service, path)
}

File_Drag_Outcome :: alicorn.File_Drag_Outcome

// drag_file makes the control, picture or panel just described one that files are
// dragged from, into another application. Call it after the control, as tooltip:
//
//	if ui.button(ctx, sample.name) { audition(app, sample) }
//	if ui.drag_file(ctx, sample.path) == .Copied { remember_export(app, sample) }
//
// A press that moves about five units becomes a drag, and then no longer activates
// the control; one that does not still does. The answer is how a drag from here
// ended, once, and .None otherwise. A host that cannot do it answers .Unavailable;
// ask can_drag_files before you promise it in a tip. Give the same files each time
// they are described: they must exist when the press comes, so make one first if
// there is none, and describe the source once it is there.
//
// On a canvas with targets, pass the target that the files belong to, usually the
// one under the pointer. A drag from another part stays the canvas's own.
//
// The keyboard and assistive technology cannot drag. Offer a Copy command as well.
drag_file :: proc(ctx: ^UI, paths: ..string, target: Canvas_Target_ID = 0) -> File_Drag_Outcome {
	return alicorn.drag_file(ctx, paths, target)
}

// can_drag_files is whether this host can drag files into other applications.
can_drag_files :: proc(ctx: ^UI) -> bool { return services_of(window_of(ctx)).file_drag.start != nil }

// schedule_after arms this window's one replaceable deadline of a class. The
// Program's on_scheduled_wake receives it.
schedule_after :: proc{schedule_after_ui, schedule_after_window}
schedule_after_ui :: proc(ctx: ^UI, class: Scheduled_Wake_Class, delay_ns: u64, loc := #caller_location) -> bool {
	return schedule_after_window(window_of(ctx), class, delay_ns, loc)
}
schedule_after_window :: proc(window: Application_Context, class: Scheduled_Wake_Class, delay_ns: u64, loc := #caller_location) -> bool {
	return alicorn.application_schedule_after(services_of(window).scheduler, class, delay_ns, loc)
}

cancel_scheduled_wake :: proc(window: Application_Context, class: Scheduled_Wake_Class) -> bool {
	scheduler := services_of(window).scheduler
	return scheduler.cancel != nil && scheduler.cancel(scheduler.data, class)
}

scheduler_stats :: proc(window: Application_Context) -> UI_Scheduler_Stats {
	scheduler := services_of(window).scheduler
	if scheduler.read_stats == nil { return {} }
	return scheduler.read_stats(scheduler.data)
}
