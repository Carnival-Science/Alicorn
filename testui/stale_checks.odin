package testui

// Stale description checks. An application that forgets an invalidation shows
// output that no longer matches its state, and nothing in the retained tree
// says so. These checks find it by describing the application once more after a
// turn has settled and asking the runtime what changed; a correct application
// changes nothing. See runtime/stale_description.odin for the mechanism.
//
// A finding is a real screen the user would have seen: the turn's own
// descriptions had finished, no work was pending, and the host would have gone
// to sleep. The same description also finds a wake that repeats for ever; see
// wake_checks.odin.

import "core:fmt"
import "core:strings"
import "core:sync"
import alicorn "alicorn:runtime"

// check_stale checks the settled handle now and returns .Stale_Description when
// describing again changed something, or .Repeating_Wake when it armed a wake.
// Handles do this after every turn unless opened with check_stale=false. The check repairs what it finds, so a second
// call returns .Ok. last_turn keeps the work counters of the turn it follows.
check_stale :: proc(handle: ^Test_Handle($T)) -> Status {
	if handle == nil || handle.runtime == nil { return .Invalid_Application }
	return turn_check_stale(handle, handle.last_turn.input)
}

// stale_text is the report of the most recent check that failed, for old data or
// for a repeating wake, or "" if none has. It is borrowed from the handle and valid until another check fails or the
// handle closes.
stale_text :: proc(handle: ^Test_Handle($T)) -> string {
	if handle == nil { return "" }
	return handle.stale_text
}

@(private)
turn_check_stale :: proc(handle: ^Test_Handle($T), input: Input_Kind) -> Status {
	if handle.window == nil {
		epoch := handle.description_epoch
		report := alicorn.stale_description_check(handle.runtime, proc(data: rawptr, rt: ^alicorn.Runtime) {
			_ = describe_pass(cast(^Test_Handle(T))data)
		}, rawptr(handle), handle.allocator)
		defer alicorn.stale_description_report_destroy(&report)
		if report.status != .Ok { return .Did_Not_Stabilize }
		// Nothing changed, so elements found before the check are still current.
		if len(report.findings) == 0 { handle.description_epoch = epoch }
		if status := settle_after_check(handle); status != .Ok { return status }
		return stale_report_record(handle, &report, input, "")
	}
	// Every open window is checked: updating one and forgetting another that
	// shows the same state is the usual mistake.
	app := handle.window.app
	result := Status.Ok
	for window in ([2]^Headless_Window{handle.window, app.child if handle.window == app.primary else app.primary}) {
		// Settling after the first check may have closed the other window.
		if window == nil || (window != app.primary && window != app.child) { continue }
		// A window whose waker has been called is about to be described anyway.
		if window != handle.window && sync.atomic_load(&window.wake_posted) { continue }
		epoch := window.description_epoch
		watch := wake_watch_begin(window)
		report := alicorn.stale_description_check(window.runtime, proc(data: rawptr, rt: ^alicorn.Runtime) {
			headless_describe_once(cast(^Headless_Window)data)
		}, rawptr(window), handle.allocator)
		armed := wake_watch_end(window, watch)
		defer alicorn.stale_description_report_destroy(&report)
		if report.status != .Ok { return .Did_Not_Stabilize }
		if len(report.findings) == 0 { window.description_epoch = epoch }
		place := ""
		if window != handle.window { place = "the application's main window" if window == app.primary else fmt.tprintf("the window %q", window.title) }
		status := stale_report_record(handle, &report, input, place)
		// Old data comes first: one report at a time, and the wake is still there
		// after the next turn.
		if status == .Ok && result == .Ok { status = wake_report_record(handle, window, armed, input, place) }
		if settled := settle_after_check(handle); settled != .Ok { return settled }
		if status != .Ok { result = status }
		if handle.window == nil { break }
	}
	_ = handle_sync(handle)
	return result
}

// stale_report_record keeps a failed check's text. place names a window other
// than the one that received the event.
@(private="file")
stale_report_record :: proc(handle: ^Test_Handle($T), report: ^alicorn.Stale_Description_Report, input: Input_Kind, place: string) -> Status {
	if alicorn.stale_description_count(report) == 0 { return .Ok }
	event := stale_event_name(handle, input)
	if place != "" { event = fmt.tprintf("%s, in %s", event, place) }
	if len(handle.stale_text) > 0 { delete(handle.stale_text, handle.allocator) }
	handle.stale_text = alicorn.stale_description_format(report, event, handle.allocator)
	handle.last_turn.message = strings.trim_space(fmt.tprintf("%s %s", handle.stale_text, handle.last_turn.message))
	return .Stale_Description
}

// settle_after_check finishes the presentation work, and any follow-up the
// application asked for, that describing again can leave behind.
@(private="file")
settle_after_check :: proc(handle: ^Test_Handle($T)) -> Status {
	if handle.window != nil {
		if headless_settle(handle.window.app) == .Ok { return .Ok }
		handle.last_turn.message = "the application did not settle after the stale description check"
		return .Did_Not_Stabilize
	}
	alicorn.description_turn_begin(handle.runtime, handle.interaction_update_policy == .Correct_After_Interaction)
	defer _ = alicorn.description_turn_end(handle.runtime, report=false)
	for _ in 0..<2*MAX_DESCRIPTIONS_PER_TURN {
		if handle.runtime.invalidated {
			if !alicorn.description_turn_next(handle.runtime) { break }
			if !describe_once(handle) { break }
		} else if alicorn.presentation_needs_frame(handle.runtime) {
			ui, ready := alicorn.begin_presentation_frame(handle.runtime)
			if ready { alicorn.end_presentation_frame(&ui) }
		} else {
			return .Ok
		}
	}
	handle.last_turn.message = "the application did not settle after the stale description check"
	return .Did_Not_Stabilize
}

@(private)
stale_event_name :: proc(handle: ^Test_Handle($T), input: Input_Kind) -> string {
	switch input {
	case .Initial_Description: return "the first description"
	case .Key:                 return fmt.tprintf("key %v", handle.last_turn.key)
	case .Text_Commit:         return "text input"
	case .Text_Preedit, .Text_Cancel: return "text composition"
	case .Pointer:             return "pointer input"
	case .Scroll:              return "scroll"
	case .Semantic_Action:     return "accessibility action"
	case .Time_Advance:        return "time advance or refresh"
	case .Wake:                return "application wake"
	case .Menu_Command:        return "menu command"
	case .Dialog_Result:       return "file dialog result"
	case .Close_Request:       return "close request"
	case .Window_Activation:   return "window activation"
	case .File_Drop:           return "file drop"
	}
	return ""
}
