package testui

// Stale description checks. An application that forgets an invalidation shows
// output that no longer matches its state, and nothing in the retained tree
// says so. These checks find it by describing the application once more after a
// turn has settled and asking the runtime what changed; a correct application
// changes nothing. See runtime/stale_description.odin for the mechanism.
//
// A finding is a real screen the user would have seen: the turn's own
// descriptions had finished, no work was pending, and the host would have gone
// to sleep.

import "core:fmt"
import "core:strings"
import alicorn "alicorn:runtime"

// check_stale checks the settled handle now and returns .Stale_Description when
// describing again changed something. Open the handle with check_stale=true to
// run it after every turn instead. The check repairs what it finds, so a second
// call returns .Ok. last_turn keeps the work counters of the turn it follows.
check_stale :: proc(handle: ^Test_Handle($T)) -> Status {
	if handle == nil || handle.runtime == nil { return .Invalid_Application }
	return turn_check_stale(handle, handle.last_turn.input)
}

// stale_text is the report of the most recent check that failed, or "" if none
// has. It is borrowed from the handle and valid until another check fails or the
// handle closes.
stale_text :: proc(handle: ^Test_Handle($T)) -> string {
	if handle == nil { return "" }
	return handle.stale_text
}

@(private)
turn_check_stale :: proc(handle: ^Test_Handle($T), input: Input_Kind) -> Status {
	rt := handle.runtime
	epoch := handle.description_epoch
	report := alicorn.stale_description_check(rt, proc(data: rawptr, rt: ^alicorn.Runtime) {
		_ = describe_pass(cast(^Test_Handle(T))data)
	}, rawptr(handle), handle.allocator)
	defer alicorn.stale_description_report_destroy(&report)
	if report.status != .Ok { return .Did_Not_Stabilize }
	// Nothing changed, so elements found before the check are still current.
	if len(report.findings) == 0 { handle.description_epoch = epoch }
	if status := settle_after_check(handle); status != .Ok { return status }
	if alicorn.stale_description_count(&report) == 0 { return .Ok }
	if len(handle.stale_text) > 0 { delete(handle.stale_text, handle.allocator) }
	handle.stale_text = alicorn.stale_description_format(&report, stale_event_name(handle, input), handle.allocator)
	handle.last_turn.message = strings.trim_space(fmt.tprintf("%s %s", handle.stale_text, handle.last_turn.message))
	return .Stale_Description
}

// settle_after_check finishes the presentation work, and any follow-up the
// application asked for, that describing again can leave behind.
@(private="file")
settle_after_check :: proc(handle: ^Test_Handle($T)) -> Status {
	for _ in 0..<2*MAX_DESCRIPTIONS_PER_TURN {
		if handle.runtime.invalidated {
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

@(private="file")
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
	}
	return ""
}
