package alicorn

// An automatic wake policy turns a repeated request into a busy application: a
// description starts background work, the work's completion wakes the
// application, the wake describes again, and the description starts the work
// again. This file reports that pattern once. It never throttles or changes what
// the host does. It is compiled into debug builds only.

import "core:time"

WAKE_LOOP_DIAGNOSTIC_ENABLED :: #config(ALICORN_WAKE_LOOP_DIAGNOSTIC, ODIN_DEBUG)

// WAKE_LOOP_REPORT_AFTER is how many wake descriptions that change nothing it
// takes to report. A wake whose description shows something new does not count,
// however many arrive, so streaming results do not reach it.
WAKE_LOOP_REPORT_AFTER :: 256

// A wake this long after the previous one starts a new count, so slow polling
// is never reported.
WAKE_LOOP_MAX_GAP_NS :: u64(250_000_000)

// A description that does change something takes this much off the count
// instead of clearing it: a caret blink or a transition between two wakes must
// not hide a loop.
@(private)
WAKE_LOOP_CHANGE_PENALTY :: 8

Wake_Loop_State :: struct {
	unchanged: int,
	frames, changes, last_wake_ns: u64,
	seen, reported: bool,
}

// wake_loop_observe is called as each application wake is delivered. It looks
// back at what happened since the previous one. Only a span holding exactly one
// description, soon after the previous wake, can count towards a loop.
@(private)
wake_loop_observe :: proc(rt: ^Runtime, now_ns: u64) {
	state := &rt.wake_loop
	if state.reported { return }
	frames := rt.stats.frames_built
	changes := wake_loop_change_count(&rt.stats)
	described := frames-state.frames
	switch {
	case !state.seen || now_ns-state.last_wake_ns > WAKE_LOOP_MAX_GAP_NS || described > 1:
		// Something else described, or the application went quiet.
		state.unchanged = 0
	case described == 1 && changes == state.changes:
		state.unchanged += 1
	case described == 1:
		state.unchanged = max(state.unchanged-WAKE_LOOP_CHANGE_PENALTY, 0)
	}
	state.seen = true
	state.frames, state.changes, state.last_wake_ns = frames, changes, now_ns
	if state.unchanged < WAKE_LOOP_REPORT_AFTER { return }
	state.reported = true
	message :: "Alicorn: possible wake loop. Application wakes keep describing the window and nothing changes. A description that starts background work, whose completion wakes the application, does this: start the work once and remember that it was started. If the wakes are deliberate, pass wake_update_policy=.Explicit and invalidate only when something changed.\n"
	record_trace_literal(rt, .Reconcile, 0, "possible wake loop: repeated wake descriptions change nothing")
	hard_error_write_default(message)
}

@(private="file")
wake_loop_change_count :: proc(stats: ^Frame_Stats) -> u64 {
	return stats.nodes_created+stats.nodes_retired+stats.layout_updates+stats.paint_updates+
		stats.composite_updates+stats.semantic_structure_changes+stats.semantic_property_changes+
		stats.surface_updates
}

@(private)
wake_loop_now_ns :: proc() -> u64 {
	return u64(time.duration_nanoseconds(time.tick_diff(time.Tick{}, time.tick_now())))
}
