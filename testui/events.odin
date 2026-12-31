package testui

// Events a platform sends an application outside its description: menus, file
// dialogs, close requests, other windows and dropped files. Each procedure
// delivers one event the way the hosts do and then runs one turn, like step.
// They need an application opened with open.

import "core:strings"
import "core:sync"
import alicorn "alicorn:runtime"

// choose_menu chooses a menu command as clicking it would. A disabled command
// returns Command_Disabled and nothing runs. Keyboard shortcuts need no special
// call: press_key(&h, .S, primary=true) runs the menu item that has it.
choose_menu :: proc(handle: ^Test_Handle($T), command: alicorn.Action_ID) -> Status {
	turn := event_begin(handle) or_return
	window := handle.window
	if window.config.on_menu_command == nil { return .Unsupported_Input }
	if !alicorn.menu_command_enabled(window.config.menus, handle.runtime, command) { return .Command_Disabled }
	_ = alicorn.hosted_runtime_menu_command(&window.hosted, command)
	return event_end(handle, .Menu_Command, turn)
}

// pending_dialog is the file dialog the application is waiting for. The request is
// borrowed until the dialog completes.
pending_dialog :: proc(handle: ^Test_Handle($T)) -> (request: alicorn.File_Dialog_Request, open: bool) {
	if handle == nil || handle.window == nil { return }
	return handle.window.dialog, handle.window.dialog_open
}

// accept_dialog completes the open dialog with the chosen paths. A save panel
// asks about replacing a file itself, so an application sees an existing path
// only after the person agreed: pass one to test overwriting.
accept_dialog :: proc(handle: ^Test_Handle($T), paths: ..string) -> Status {
	return dialog_complete(handle, .Accepted, paths, "")
}

// cancel_dialog completes the open dialog as its Cancel button does.
cancel_dialog :: proc(handle: ^Test_Handle($T)) -> Status { return dialog_complete(handle, .Cancelled, nil, "") }

// fail_dialog reports that the platform could not show or finish the dialog.
fail_dialog :: proc(handle: ^Test_Handle($T), message: string) -> Status {
	return dialog_complete(handle, .Error, nil, message)
}

@(private="file")
dialog_complete :: proc(handle: ^Test_Handle($T), status: alicorn.Dialog_Status, paths: []string, message: string) -> Status {
	turn := event_begin(handle) or_return
	window := handle.window
	if !window.dialog_open { return .No_Dialog }
	if status == .Accepted && (len(paths) == 0 || (len(paths) > 1 && !window.dialog.allow_many)) { return .No_Dialog }
	result := alicorn.File_Dialog_Result{id=window.dialog.id, status=status, selected_filter=-1}
	result.paths = make([dynamic]string, handle.allocator)
	for path in paths { append(&result.paths, strings.clone(path, handle.allocator)) }
	result.error = strings.clone(message, handle.allocator)
	defer alicorn.file_dialog_result_destroy(&result, handle.allocator)
	// The panel is gone before on_dialog runs, so it may open another.
	headless_dialog_clear(window)
	_ = alicorn.hosted_runtime_dialog(&window.hosted, &result)
	return event_end(handle, .Dialog_Result, turn)
}

// request_close presses the window's close button. on_close_requested may allow
// or defer it; closed says which happened. Closing the primary window ends the
// application, but on_stop waits for close so a test can still read its state.
request_close :: proc(handle: ^Test_Handle($T)) -> Status {
	turn := event_begin(handle) or_return
	window := handle.window
	result, _ := alicorn.hosted_runtime_request_close(&window.hosted)
	if result == .Allow {
		if window == window.app.primary { window.app.exited = true } else { window.app.close_child = true }
	}
	return event_end(handle, .Close_Request, turn)
}

// closed reports whether the window is gone, whoever closed it. For the primary
// window it also covers ui.quit.
closed :: proc(handle: ^Test_Handle($T)) -> bool {
	return handle == nil || handle.runtime == nil || (handle.window != nil && handle.window.app.exited)
}

// secondary_window is the window the application opened with ui.open_window, or nil.
// The handle stays valid until the application's own handle closes, so closed
// can be asked of it afterwards.
secondary_window :: proc(handle: ^Test_Handle($T)) -> ^Test_Window {
	if handle == nil || handle.window == nil || handle.window.app.child == nil { return nil }
	for data in handle.window.app.handles {
		candidate := cast(^Test_Window)data
		if candidate.window == handle.window.app.child { return candidate }
	}
	return nil
}

// activate brings a window to the front, and deactivate switches to another
// application. Typing or clicking in a window activates it first.
activate :: proc(handle: ^Test_Handle($T)) -> Status { return window_set_active(handle, true) }
deactivate :: proc(handle: ^Test_Handle($T)) -> Status { return window_set_active(handle, false) }

@(private="file")
window_set_active :: proc(handle: ^Test_Handle($T), active: bool) -> Status {
	turn := event_begin(handle) or_return
	app := handle.window.app
	if active { headless_activate(app, handle.window) } else if app.active == handle.window { headless_activate(app, nil) }
	return event_end(handle, .Window_Activation, turn)
}

// drop_file drops one file from another application on the window.
drop_file :: proc(handle: ^Test_Handle($T), path: string) -> Status {
	turn := event_begin(handle) or_return
	if handle.window.config.on_file_drop == nil { return .Unsupported_Input }
	_ = alicorn.hosted_runtime_file_drop(&handle.window.hosted, path)
	return event_end(handle, .File_Drop, turn)
}

// wake_pending reports whether a worker has called the window's waker since the
// last wake. It may be read while workers run. Call wake to deliver it.
wake_pending :: proc(handle: ^Test_Handle($T)) -> bool {
	return handle != nil && handle.window != nil && sync.atomic_load(&handle.window.wake_posted)
}

// clipboard_text is the text on the test's own clipboard, which every window
// shares. It is borrowed until the clipboard changes.
clipboard_text :: proc(handle: ^Test_Handle($T)) -> string {
	return handle.window.app.clipboard if handle != nil && handle.window != nil else ""
}

// dragged_files is what was last dragged out of a window with ui.drag_file or
// ui.start_file_drag. It is borrowed until the next such drag.
dragged_files :: proc(handle: ^Test_Handle($T)) -> []string {
	return handle.window.app.dragged[:] if handle != nil && handle.window != nil else nil
}

// set_file_drag_outcome says how drags out of a window end from here on. Without
// it another application takes the files.
set_file_drag_outcome :: proc(handle: ^Test_Handle($T), outcome: alicorn.File_Drag_Outcome) {
	if handle != nil && handle.window != nil { handle.window.app.drag_outcome = outcome }
}

// refuse_file_drags makes the window one of a host that cannot drag files out.
refuse_file_drags :: proc(handle: ^Test_Handle($T)) {
	if handle != nil && handle.window != nil { handle.window.runtime.application_services.file_drag = {} }
}

set_clipboard_text :: proc(handle: ^Test_Handle($T), text: string) {
	if handle != nil && handle.window != nil { headless_set_clipboard(handle.window.app, text) }
}

@(private="file")
Event_Turn :: struct {
	stats: alicorn.Frame_Stats,
	trace_sequence, semantic_revision: u64,
}

@(private="file")
event_begin :: proc(handle: ^Test_Handle($T)) -> (turn: Event_Turn, status: Status) {
	if handle == nil { return {}, .Invalid_Application }
	if closed(handle) { return {}, .Window_Closed }
	if handle.window == nil { return {}, .Unsupported_Input }
	handle_sync(handle)
	handle.last_binding_command = {}
	rt := handle.runtime
	return {alicorn.frame_stats_snapshot(rt), alicorn.trace_sequence(rt), alicorn.semantic_revision(rt)}, .Ok
}

@(private="file")
event_end :: proc(handle: ^Test_Handle($T), input: Input_Kind, turn: Event_Turn) -> Status {
	return run_descriptions(handle, input, stats_before=turn.stats,
		trace_sequence_before=turn.trace_sequence, semantic_revision_before=turn.semantic_revision)
}

// primary_menu_shortcut follows macOS, where the one menu bar belongs to the
// primary window and also answers shortcuts pressed in another window, unless that
// window's own menus have the command, even where it is disabled. The press itself
// still goes to the window that has the keyboard.
@(private)
primary_menu_shortcut :: proc(handle: ^Test_Handle($T), input: Input) {
	when ODIN_OS == .Darwin {
		if handle.window == nil || handle.window == handle.window.app.primary { return }
		defer handle.window.menu_shortcut_matched = false
		if handle.window.menu_shortcut_matched { return }
		event := testui_key_event(handle, input, false, false)
		command, _ := alicorn.menu_shortcut_press(handle.window.app.primary.config.menus,
			menu_key_rune(event.key), event.modifiers, event.repeat)
		if menus_have_command(handle.window.config.menus, command) { return }
		_, _ = alicorn.hosted_runtime_menu_shortcut(&handle.window.app.primary.hosted,
			menu_key_rune(event.key), event.modifiers, event.repeat)
	}
}

@(private="file")
menus_have_command :: proc(menus: []alicorn.Menu, command: alicorn.Action_ID) -> bool {
	items_have_command :: proc(items: []alicorn.Menu_Item, command: alicorn.Action_ID) -> bool {
		for item in items {
			if item.kind == .Command && item.command == command || items_have_command(item.items, command) { return true }
		}
		return false
	}
	for menu in menus {
		if menu.command == command || items_have_command(menu.items, command) { return true }
	}
	return false
}

// Scheduled_Work is what a settled window waits for: work that runs only when
// time passes. Work that is ready now has already run when an input returns.
Scheduled_Work :: struct {
	kinds:   bit_set[alicorn.Hosted_Work],
	// next is the first to run, after next_ns more nanoseconds. Read them only
	// when kinds is not empty.
	next:    alicorn.Hosted_Work,
	next_ns: u64,
}

// scheduled_work reports what a window waits for, from the table its host sleeps
// by. Nothing runs. An idle window has no kinds; one with a focused text field
// has {.Caret_Blink}. A handle from open_host has no host, so it reports none.
scheduled_work :: proc(handle: ^Test_Handle($T)) -> (work: Scheduled_Work) {
	if handle == nil || handle.window == nil { return }
	now := handle.window.app.now_ns
	due, status := alicorn.hosted_runtime_deadlines(&handle.window.hosted, now)
	if status != .Ok { return }
	for deadline, kind in due {
		if deadline == 0 { continue }
		wait := deadline-now if deadline > now else 0
		if work.kinds == {} || wait < work.next_ns { work.next, work.next_ns = kind, wait }
		work.kinds += {kind}
	}
	return
}
