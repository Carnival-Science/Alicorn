#+build !js

package stale_check_host

import "core:fmt"
import alicorn "alicorn:runtime"

// Sampled stale description checks for the native hosts. Build with
// -define:ALICORN_CHECK_STALE=true to describe the application once more
// whenever a window is about to wait for input, and print whatever that
// changed. The check has to happen there rather than after a description: a
// forgotten invalidation is exactly the case that never describes again.
//
// The define is off by default and leaves no code in the host loops.
ENABLED :: #config(ALICORN_CHECK_STALE, false)

// At most four checks a second for each window. A description that starts
// background work wakes the host when the work completes, and without a limit
// the two would feed each other.
INTERVAL_NS :: u64(250_000_000)

// State is shared by every window of one host.
State :: struct {
	checks: u64,
	// Each source line is reported once for each kind of change, so a fault that
	// repeats on every keystroke stays readable.
	reported: map[Site]bool,
}

// Window is what one Runtime remembers between checks. Its zero value is ready.
Window :: struct {
	checked: bool,
	last_ns: u64,
	// The Runtime's cause counter after the last check. Every input, wake and
	// callback advances it, so an idle application is not checked again.
	sequence: u64,
}

Site :: struct {
	file: string,
	line: int,
	change: alicorn.Stale_Description_Change,
	unstable: bool,
}

init :: proc(state: ^State, allocator := context.allocator) {
	state^ = {reported=make(map[Site]bool, allocator=allocator)}
}

// before_wait checks rt if something was delivered since its last check. ran
// means it was described again: the host must then draw any pending repair
// before it sleeps. Otherwise remaining_ns is how long the host may wait before
// a check is due, or 0 when none is.
before_wait :: proc(
	state: ^State,
	window: ^Window,
	rt: ^alicorn.Runtime,
	now_ns: u64,
	describe: alicorn.Stale_Description_Proc,
	data: rawptr,
) -> (remaining_ns: u64, ran: bool) {
	if state == nil || window == nil || rt == nil || describe == nil { return }
	if window.checked {
		if window.sequence == rt.cause_sequence { return }
		if due := window.last_ns+INTERVAL_NS; now_ns < due { return due-now_ns, false }
	}
	event := last_event(rt)
	defer if len(event) > 0 { delete(event, context.allocator) }
	report := alicorn.stale_description_check(rt, describe, data)
	defer alicorn.stale_description_report_destroy(&report)
	if report.status == .Not_Settled { return }
	window^ = {checked=true, last_ns=now_ns, sequence=rt.cause_sequence}
	state.checks += 1
	fresh := false
	for finding in report.findings {
		site := Site{finding.file, finding.line, finding.change, finding.unstable}
		if site in state.reported { continue }
		site.file = fmt.aprintf("%s", finding.file, allocator=state.reported.allocator)
		state.reported[site] = true
		fresh = true
	}
	if fresh {
		formatted := alicorn.stale_description_format(&report, event, context.allocator)
		defer delete(formatted, context.allocator)
		fmt.eprintln(formatted)
	}
	return 0, true
}

// last_event names what the host last delivered, copied because the check's own
// trace events can reuse the entry.
@(private)
last_event :: proc(rt: ^alicorn.Runtime) -> string {
	count := min(rt.trace.count, len(rt.trace.events))
	for offset in 0..<count {
		event := rt.trace.events[(rt.trace.next-1-offset+len(rt.trace.events)) % len(rt.trace.events)]
		if event.kind == .Cause { return fmt.aprintf("%s", event.reason, allocator=context.allocator) }
	}
	return ""
}

// finish prints the totals and releases state.
finish :: proc(state: ^State) {
	if state == nil { return }
	fmt.eprintfln("Alicorn: %d stale description checks, %d places reported", state.checks, len(state.reported))
	destroy(state)
}

destroy :: proc(state: ^State) {
	if state == nil { return }
	allocator := state.reported.allocator
	for site in state.reported { delete(site.file, allocator) }
	delete(state.reported)
	state^ = {}
}
