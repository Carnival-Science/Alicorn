package testui

// Settled-layout overflow report access (issue #348). The runtime audits the
// settled tree and retains distinct findings with source locations; these
// wrappers expose the same report in the style of stale_text for headless
// tests, without per-element geometry assertions.

import "core:fmt"
import "core:strings"
import alicorn "alicorn:runtime"

// layout_overflow_report copies the current overflow findings for the handle's
// runtime. Release the returned report with alicorn.layout_overflow_report_destroy.
layout_overflow_report :: proc(
	handle: ^Test_Handle($T),
	allocator := context.allocator,
) -> alicorn.Layout_Overflow_Report {
	if handle == nil { return alicorn.layout_overflow_report(nil, allocator) }
	return alicorn.layout_overflow_report(handle.runtime, allocator)
}

// layout_overflow_text formats the current overflow report for a person. It
// returns "" when the settled layout is quiet. The string uses allocator and is
// owned by the caller.
layout_overflow_text :: proc(
	handle: ^Test_Handle($T),
	allocator := context.allocator,
) -> string {
	report := layout_overflow_report(handle, allocator)
	defer alicorn.layout_overflow_report_destroy(&report)
	return alicorn.layout_overflow_format(&report, allocator)
}

// layout_overflow_count reports how many distinct overflow findings are
// currently retained for the handle.
layout_overflow_count :: proc(handle: ^Test_Handle($T)) -> int {
	report := layout_overflow_report(handle, context.allocator)
	defer alicorn.layout_overflow_report_destroy(&report)
	return alicorn.layout_overflow_count(&report)
}

// overflow_text is the report of the most recent check that failed with
// Status.Layout_Overflow, or "" when that check passed. It is borrowed from the
// handle and valid until the next turn or close.
overflow_text :: proc(handle: ^Test_Handle($T)) -> string {
	if handle == nil { return "" }
	return handle.overflow_text
}

// check_overflow checks the settled handle now and returns .Layout_Overflow when
// the runtime retains an overflow finding, or .Ok otherwise. Handles do this
// after every settled turn unless opened with check_overflow=false.
check_overflow :: proc(handle: ^Test_Handle($T)) -> Status {
	if handle == nil || handle.runtime == nil { return .Invalid_Application }
	return turn_check_overflow(handle, .Time_Advance)
}

@(private)
turn_check_overflow :: proc(handle: ^Test_Handle($T), input: Input_Kind) -> Status {
	if handle == nil || handle.runtime == nil { return .Ok }
	report := alicorn.layout_overflow_report(handle.runtime, handle.allocator)
	defer alicorn.layout_overflow_report_destroy(&report)
	if alicorn.layout_overflow_count(&report) == 0 {
		if len(handle.overflow_text) > 0 {
			delete(handle.overflow_text, handle.allocator)
			handle.overflow_text = ""
		}
		return .Ok
	}
	if len(handle.overflow_text) > 0 { delete(handle.overflow_text, handle.allocator) }
	event := stale_event_name(handle, input)
	report_text := alicorn.layout_overflow_format(&report, handle.allocator)
	if len(event) > 0 {
		handle.overflow_text = strings.concatenate({report_text, fmt.tprintf("  after: %s\n", event)}, handle.allocator)
		delete(report_text, handle.allocator)
	} else {
		handle.overflow_text = report_text
	}
	if len(handle.last_turn.message) > 0 {
		handle.last_turn.message = fmt.tprintf("%s %s", handle.overflow_text, handle.last_turn.message)
	} else {
		handle.last_turn.message = handle.overflow_text
	}
	return .Layout_Overflow
}
