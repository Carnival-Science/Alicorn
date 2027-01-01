package testui

// The host testui.open runs an application in. It drives the same
// Hosted_Runtime the SDL3 and browser hosts drive, so what an application's
// callbacks see here is decided by production code. Only what a platform would
// supply is replaced: the clock, the clipboard, the file panel, the window
// system and the event queue. Nothing in it waits or reads real time.

import "core:mem"
import "core:strings"
import "core:sync"
import clipboard "alicorn:host/clipboard"
import alicorn "alicorn:runtime"

// HEADLESS_LOOP_LIMIT bounds the host-loop turns one input may need. An
// application that keeps asking for another turn reports Did_Not_Stabilize.
HEADLESS_LOOP_LIMIT :: 32

// Secondary_Window stands for the state of a window the application opened.
// The test already holds that state, so its handle does not repeat the type.
Secondary_Window :: struct {}

// Test_Window is a window opened with ui.open_window. Every testui procedure
// accepts it as it accepts the primary window's handle.
Test_Window :: Test_Handle(Secondary_Window)

@(private)
Headless_App :: struct {
	allocator: mem.Allocator,
	now_ns:    u64,
	primary:   ^Headless_Window,
	// The native hosts allow one secondary window, so this one does too.
	child:     ^Headless_Window,
	// active has the keyboard. It is nil while another application does.
	active:    ^Headless_Window,
	clipboard: string,
	dragged:      [dynamic]string, // the files of the last drag out of a window
	drag_outcome: alicorn.File_Drag_Outcome,
	pending_window:     alicorn.Hosted_Window_Description,
	has_pending_window: bool,
	close_child:        bool,
	exited:             bool,
	check_stale:        bool,
	check_overflow:     bool,
	// handles holds each secondary window's ^Test_Window, untyped because a
	// handle points back here. They outlive their windows, so a test may still
	// ask a closed one whether it is closed.
	handles: [dynamic]rawptr,
}

@(private)
Headless_Window :: struct {
	app:     ^Headless_App,
	hosted:  alicorn.Hosted_Runtime,
	runtime: ^alicorn.Runtime,
	config:  alicorn.Hosted_Runtime_Config,
	title:         string,
	always_on_top: bool,
	always_on_top_refused: bool,
	wake_posted:    bool,
	quit_requested: bool,
	dialog:         alicorn.File_Dialog_Request,
	dialog_open:    bool,
	dialog_id:      u64,
	composition_owner: alicorn.Node_ID,
	// menu_shortcut_matched is whether this window's own menus took the last key.
	menu_shortcut_matched: bool,
	next_wake_ns:      u64,
	description_epoch: u64,
	// descriptions is this turn's count, and discarded how many of them
	// delivered input.
	descriptions: int,
	discarded:    int,
	hard_errors:  strings.Builder,
	// repeating_wakes were reported and are still armed by every description.
	repeating_wakes: bit_set[alicorn.Scheduled_Wake_Class],
}

@(private)
headless_window_make :: proc(app: ^Headless_App, title: string) -> ^Headless_Window {
	window := new(Headless_Window, app.allocator)
	if window == nil { return nil }
	window.app = app
	window.title = strings.clone(title, app.allocator)
	window.hard_errors = strings.builder_make(app.allocator)
	return window
}

// headless_window_start creates the window's runtime. config holds the
// application's callbacks; everything a host supplies is filled in here.
@(private)
headless_window_start :: proc(
	window: ^Headless_Window,
	config: alicorn.Hosted_Runtime_Config,
	width, height: int,
	scale: f32,
) -> Status {
	context.allocator = window.app.allocator
	config := config
	config.logical_width, config.logical_height = width, height
	config.pixel_width, config.pixel_height = int(f32(width)*scale+0.5), int(f32(height)*scale+0.5)
	config.dpi_scale = scale
	config.runtime = {persistent_allocator=window.app.allocator, scratch_backing_allocator=window.app.allocator}
	config.wake_allocator = window.app.allocator
	config.post_wake_data = rawptr(window)
	config.post_wake = proc(data: rawptr) -> bool {
		sync.atomic_store(&(cast(^Headless_Window)data).wake_posted, true)
		return true
	}
	config.monotonic_now_data = rawptr(window.app)
	config.monotonic_now = proc(data: rawptr) -> u64 { return (cast(^Headless_App)data).now_ns }
	config.host_services = headless_services(window)
	window.config = config
	if alicorn.hosted_runtime_init(&window.hosted, config) != .Ok { return .Invalid_Application }
	window.runtime, _ = alicorn.hosted_runtime_borrow(&window.hosted)
	_ = alicorn.set_presentation_scale(window.runtime, scale, scale)
	alicorn.hard_error_set_sink(window.runtime, rawptr(window), headless_hard_error)
	if !alicorn.text_engine_load_default_fonts(window.runtime) { return .Font_Initialization_Failed }
	return .Ok
}

@(private)
headless_window_destroy :: proc(window: ^Headless_Window) {
	if window == nil { return }
	allocator := window.app.allocator
	_ = alicorn.hosted_runtime_destroy(&window.hosted)
	headless_dialog_clear(window)
	strings.builder_destroy(&window.hard_errors)
	delete(window.title, allocator)
	free(window, allocator)
}

@(private)
headless_app_destroy :: proc(app: ^Headless_App) {
	if app == nil { return }
	allocator := app.allocator
	headless_close_child(app)
	headless_window_destroy(app.primary)
	for data in app.handles {
		handle := cast(^Test_Window)data
		handle_strings_destroy(handle)
		free(handle, allocator)
	}
	delete(app.handles)
	delete(app.clipboard, allocator)
	for path in app.dragged { delete(path, allocator) }
	delete(app.dragged)
	free(app, allocator)
}

// The hosted runtime reports hard errors to a developer's console. A test reads
// them from its turn instead.
@(private="file")
headless_hard_error :: proc(data: rawptr, text: string) {
	window := cast(^Headless_Window)data
	// Not an authoring error. The turn reports it as Did_Not_Stabilize.
	if strings.has_prefix(text, "[alicorn] interface did not settle") { return }
	rest := text
	for line in strings.split_lines_iterator(&rest) {
		if strings.has_prefix(line, "[alicorn] hard authoring error") { continue }
		strings.write_string(&window.hard_errors, line)
		strings.write_byte(&window.hard_errors, '\n')
	}
}

// always_on_top is whether the application's window is kept above others.
always_on_top :: proc(handle: ^Test_Handle($T)) -> bool {
	return handle != nil && handle.window != nil && handle.window.always_on_top
}

// refuse_always_on_top makes ui.set_primary_window_always_on_top fail from here
// on, as a host that cannot pin a window does.
refuse_always_on_top :: proc(handle: ^Test_Handle($T), refuse := true) {
	if handle != nil && handle.window != nil { handle.window.always_on_top_refused = refuse }
}

// ---------------------------------------------------------------------------
// Platform services

@(private="file")
headless_services :: proc(window: ^Headless_Window) -> alicorn.Hosted_Host_Services {
	return {
		windows={
			data=rawptr(window.app),
			open=headless_open_window,
			close=proc(data: rawptr) {
				app := cast(^Headless_App)data
				if app.has_pending_window { headless_cancel_pending_window(app) } else if app.child != nil { app.close_child = true }
			},
			set_always_on_top=proc(data: rawptr, always_on_top: bool) -> bool {
				app := cast(^Headless_App)data
				if app.child == nil { return false }
				app.child.always_on_top = always_on_top
				return true
			},
			set_title=proc(data: rawptr, title: string) -> bool {
				app := cast(^Headless_App)data
				if app.child == nil { return false }
				delete(app.child.title, app.allocator)
				app.child.title = strings.clone(title, app.allocator)
				return true
			},
			set_primary_always_on_top=proc(data: rawptr, always_on_top: bool) -> bool {
				window := (cast(^Headless_App)data).primary
				if window.always_on_top_refused { return false }
				window.always_on_top = always_on_top
				return true
			},
		},
		dialogs={data=rawptr(window), show_file=headless_show_dialog},
		quit={data=rawptr(window), request=proc(data: rawptr) { (cast(^Headless_Window)data).quit_requested = true }},
		rebind={data=rawptr(window), request=proc(data: rawptr) {
			window := cast(^Headless_Window)data
			_ = alicorn.hosted_runtime_bindings_update(&window.hosted, window.config.bindings)
		}},
		clipboard={
			data=rawptr(window.app),
			get_text=proc(data: rawptr, allocator: mem.Allocator) -> (text: string, ok: bool) {
				return strings.clone((cast(^Headless_App)data).clipboard, allocator), true
			},
			set_text=proc(data: rawptr, text: string) -> bool {
				headless_set_clipboard(cast(^Headless_App)data, text)
				return true
			},
		},
		file_drag={data=rawptr(window.app), start=headless_file_drag},
	}
}

@(private="file")
headless_file_drag :: proc(data: rawptr, paths: []string) -> alicorn.File_Drag_Outcome {
	app := cast(^Headless_App)data
	for path in app.dragged { delete(path, app.allocator) }
	clear(&app.dragged)
	app.dragged.allocator = app.allocator
	for path in paths { append(&app.dragged, strings.clone(path, app.allocator)) }
	return app.drag_outcome if app.drag_outcome != .None else .Copied
}

@(private)
headless_set_clipboard :: proc(app: ^Headless_App, text: string) {
	copy := strings.clone(text, app.allocator)
	delete(app.clipboard, app.allocator)
	app.clipboard = copy
}

// ui.read_clipboard_text and ui.write_clipboard_text use this form.
@(private)
headless_clipboard_service :: proc(app: ^Headless_App) -> clipboard.Clipboard_Service {
	return {
		data=rawptr(app),
		read_text=proc(
			data: rawptr, id: clipboard.Clipboard_Request_ID,
			completion_data: rawptr, completion: clipboard.Clipboard_Completion_Proc,
		) -> bool {
			completion(completion_data, id, .Success, (cast(^Headless_App)data).clipboard)
			return true
		},
		write_text=proc(
			data: rawptr, id: clipboard.Clipboard_Request_ID, text: string,
			completion_data: rawptr, completion: clipboard.Clipboard_Completion_Proc,
		) -> bool {
			headless_set_clipboard(cast(^Headless_App)data, text)
			if completion != nil { completion(completion_data, id, .Success, "") }
			return true
		},
	}
}

@(private="file")
headless_open_window :: proc(data: rawptr, description: alicorn.Hosted_Window_Description) -> bool {
	app := cast(^Headless_App)data
	if app.child != nil || app.has_pending_window || app.exited || description.config.render == nil { return false }
	app.pending_window = description
	app.pending_window.title = strings.clone(description.title if description.title != "" else "Alicorn tool window", app.allocator)
	app.has_pending_window = true
	return true
}

@(private)
headless_cancel_pending_window :: proc(app: ^Headless_App) {
	if !app.has_pending_window { return }
	pending := app.pending_window
	app.pending_window, app.has_pending_window = {}, false
	if pending.on_open_failed != nil { pending.on_open_failed(pending.config.state) }
	delete(pending.title, app.allocator)
}

// headless_create_pending_window opens the window at the point in the loop
// where the native host does: after the callback that asked has returned.
@(private="file")
headless_create_pending_window :: proc(app: ^Headless_App) -> Status {
	if !app.has_pending_window { return .Ok }
	pending := app.pending_window
	app.pending_window, app.has_pending_window = {}, false
	defer delete(pending.title, app.allocator)
	defer alicorn.application_windows_changed(app.primary.runtime)
	window := headless_window_make(app, pending.title)
	handle := new(Test_Window, app.allocator)
	if window == nil || handle == nil { return .Allocation_Failed }
	window.always_on_top = pending.always_on_top
	config := pending.config
	app.child = window
	width := pending.width if pending.width > 0 else 640
	height := pending.height if pending.height > 0 else 480
	status := headless_window_start(window, config, width, height, headless_scale(app))
	if status != .Ok { return status }
	headless_handle_init(handle, window, width, height)
	handle.check_stale = app.check_stale
	handle.check_overflow = app.check_overflow
	append(&app.handles, rawptr(handle))
	// A new window comes to the front.
	headless_activate(app, window)
	return .Ok
}

@(private="file")
headless_scale :: proc(app: ^Headless_App) -> f32 { return app.primary.config.dpi_scale }

@(private)
headless_close_child :: proc(app: ^Headless_App) {
	headless_cancel_pending_window(app)
	app.close_child = false
	window := app.child
	if window == nil { return }
	was_active := app.active == window
	app.child = nil
	if was_active { app.active = nil }
	for data in app.handles {
		handle := cast(^Test_Window)data
		if handle.window == window { handle.window, handle.runtime = nil, nil }
	}
	headless_window_destroy(window)
	alicorn.application_windows_changed(app.primary.runtime)
	if was_active && !app.exited { headless_activate(app, app.primary) }
}

// headless_activate moves the keyboard between windows. window is nil when
// another application takes it.
@(private)
headless_activate :: proc(app: ^Headless_App, window: ^Headless_Window) {
	if app.active == window { return }
	if app.active != nil {
		app.active.composition_owner = 0
		_ = alicorn.hosted_runtime_focus_changed(&app.active.hosted, false)
	}
	app.active = window
	if window != nil { _ = alicorn.hosted_runtime_focus_changed(&window.hosted, true) }
}

@(private="file")
headless_show_dialog :: proc(data: rawptr, request: alicorn.File_Dialog_Request) -> bool {
	window := cast(^Headless_Window)data
	allocator := window.app.allocator
	if window.dialog_open { return false }
	window.dialog = request
	if request.id == {} {
		window.dialog_id += 1
		window.dialog.id = alicorn.Dialog_ID(window.dialog_id)
	}
	window.dialog.title = strings.clone(request.title, allocator)
	window.dialog.initial_location = strings.clone(request.initial_location, allocator)
	window.dialog.accept_label = strings.clone(request.accept_label, allocator)
	window.dialog.cancel_label = strings.clone(request.cancel_label, allocator)
	window.dialog.filters = make([]alicorn.Dialog_Filter, len(request.filters), allocator)
	for filter, index in request.filters {
		window.dialog.filters[index] = {strings.clone(filter.name, allocator), strings.clone(filter.pattern, allocator)}
	}
	window.dialog_open = true
	return true
}

@(private)
headless_dialog_clear :: proc(window: ^Headless_Window) {
	allocator := window.app.allocator
	delete(window.dialog.title, allocator)
	delete(window.dialog.initial_location, allocator)
	delete(window.dialog.accept_label, allocator)
	delete(window.dialog.cancel_label, allocator)
	for filter in window.dialog.filters {
		delete(filter.name, allocator)
		delete(filter.pattern, allocator)
	}
	delete(window.dialog.filters, allocator)
	window.dialog, window.dialog_open = {}, false
}

// ---------------------------------------------------------------------------
// The host loop

@(private)
headless_describe_once :: proc(window: ^Headless_Window) {
	if alicorn.hosted_runtime_describe_once(&window.hosted, window.app.now_ns) == .Ok { window.description_epoch += 1 }
}

// headless_windows_update shows each window what the other changed.
@(private="file")
headless_windows_update :: proc(app: ^Headless_App) {
	if app.child == nil { return }
	_ = alicorn.application_windows_update({app.primary.runtime, app.child.runtime})
}

// headless_settle runs the host loop until every window would sleep. Time does
// not pass, so only work that is already due runs.
@(private)
headless_settle :: proc(app: ^Headless_App) -> Status {
	if app.primary != nil { app.primary.descriptions, app.primary.discarded = 0, 0 }
	if app.child != nil { app.child.descriptions, app.child.discarded = 0, 0 }
	for _ in 0..<HEADLESS_LOOP_LIMIT {
		if status := headless_create_pending_window(app); status != .Ok { return status }
		if app.close_child { headless_close_child(app) }
		busy := false
		for window in ([2]^Headless_Window{app.primary, app.child}) {
			if window == nil { continue }
			if window.runtime.invalidated && window.descriptions-window.discarded >= MAX_DESCRIPTIONS_PER_TURN { return .Did_Not_Stabilize }
			discarded := window.runtime.stats.descriptions_discarded
			result := alicorn.hosted_runtime_step(&window.hosted, app.now_ns)
			#partial switch result.status {
			case .Ok:
			case .Motion_Failed: return .Motion_Failure
			case: return .Invalid_Time
			}
			window.descriptions += int(result.description_passes)
			window.discarded += int(window.runtime.stats.descriptions_discarded-discarded)
			window.description_epoch += u64(result.description_passes)
			window.next_wake_ns = result.next_wake_ns
			headless_windows_update(app)
			busy ||= window.runtime.invalidated || alicorn.presentation_needs_frame(window.runtime) ||
				(result.next_wake_ns != 0 && result.next_wake_ns <= app.now_ns)
		}
		// The second window may have just asked for the first.
		busy ||= app.primary.runtime.invalidated
		if app.primary.quit_requested {
			app.exited = true
			return .Ok
		}
		if app.child != nil && app.child.quit_requested { app.close_child = true }
		if !busy && !app.close_child && !app.has_pending_window { return .Ok }
	}
	return .Did_Not_Stabilize
}

// headless_advance lets time pass as a host does: it wakes at each deadline in
// turn, so a timer that starts another one runs both at the right times.
@(private)
headless_advance :: proc(app: ^Headless_App, delta_ns: u64, turn: ^Turn_Report, window: ^Headless_Window) -> Status {
	target := app.now_ns+delta_ns
	for !app.exited {
		next := target
		for candidate in ([2]^Headless_Window{app.primary, app.child}) {
			if candidate != nil && candidate.next_wake_ns != 0 { next = min(next, max(candidate.next_wake_ns, app.now_ns)) }
		}
		app.now_ns = next
		if next == target {
			// Hosts draw motion on a frame cadence. One frame lands exactly at the
			// end, so a test sees the picture for the time it asked about.
			for candidate in ([2]^Headless_Window{app.primary, app.child}) {
				if candidate == nil { continue }
				deadline := &candidate.hosted.state.motion_deadline_ns
				if deadline^ != 0 { deadline^ = min(deadline^, target) }
			}
		}
		status := headless_settle(app)
		if app.primary == window || app.child == window {
			turn.descriptions += window.descriptions
			turn.discarded += window.discarded
		}
		if status != .Ok { return status }
		if app.now_ns == target { break }
	}
	return .Ok
}
