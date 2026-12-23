package alicorn

import "core:fmt"
import "core:strings"

// Hard authoring errors (#301).
//
// append_diagnostic is the one producer of hard errors: a programming mistake
// such as a repeated widget identity, an unbalanced scope, or an argument the
// runtime rejected. The runtime keeps its first-declaration-wins rejection (the
// later widget is not described, so the retained tree is never corrupted) and
// records the error here so every host and the headless test harness can report
// it through one outcome instead of each rediscovering `hard_error`.
//
// Three pieces of state are deliberately separate:
//
//   - Runtime.hard_error / Runtime.diagnostic describe the most recently
//     completed description. They latch while the error persists and clear when
//     a later description completes without any new hard error.
//   - Hard_Error_State.sequence counts every hard error ever recorded, so a
//     caller can ask "did anything go wrong since I last looked" without
//     retaining text.
//   - Hard_Error_State.queued holds the distinct messages of the current error
//     episode that no host has reported yet. An episode starts with the first
//     error after a clean description and ends at the next clean description.
//     Within one episode a repeated message is never queued again, and at most
//     HARD_ERROR_EPISODE_LIMIT distinct messages are kept, so a runtime that
//     rebuilds a broken description every frame produces bounded output. After
//     a clean description the episode resets, so a later recurrence is reported
//     again.
//
// Valid descriptions do none of this work: a clean end_frame compares two
// counters and returns. Allocation happens only when an error is recorded.

HARD_ERROR_EPISODE_LIMIT :: 8

// HARD_ERROR_OVERFLOW_TRACK_LIMIT bounds how many distinct messages beyond the
// episode limit are remembered so that a repeat of one is not counted again. Past
// it the overflow count stops growing, stays a true lower bound, and is
// reported as such.
HARD_ERROR_OVERFLOW_TRACK_LIMIT :: 32

// HARD_ERROR_OUTPUT_ENABLED chooses whether a host that flushes hard errors
// writes them to standard error when no sink is installed. It defaults on for
// development builds (debug info or an optimization level below -o:speed, which
// is what tools/run and an unflagged `odin build` produce) and off for -o:speed
// release builds. Build with -define:ALICORN_HARD_ERROR_OUTPUT=true or =false to
// override. Detection and rejection do not depend on this switch.
HARD_ERROR_OUTPUT_ENABLED :: #config(
	ALICORN_HARD_ERROR_OUTPUT,
	ODIN_DEBUG || ODIN_OPTIMIZATION_MODE == .None || ODIN_OPTIMIZATION_MODE == .Minimal,
)

// Hard_Error_Sink_Proc receives one formatted report (one or more messages, each
// preceded by a header line). The text is valid only for the call.
Hard_Error_Sink_Proc :: proc(data: rawptr, text: string)

Hard_Error_State :: struct {
	sequence: u64,
	// frame_end_sequence is sequence at the previous completed description. A
	// description is clean when no error was recorded since then, which also
	// counts errors raised by callbacks between descriptions.
	frame_end_sequence: u64,
	episode_hashes: [HARD_ERROR_EPISODE_LIMIT]u64,
	episode_count: int,
	queued: [HARD_ERROR_EPISODE_LIMIT]string,
	queued_count: int,
	// Distinct messages of this episode that did not fit the episode limit or the
	// queue, remembered by hash so a repeat is folded instead of counted again.
	// overflow_saturated means more overflow messages arrived than are remembered,
	// so the count is a lower bound that no longer grows this episode.
	// overflow_unreported counts the messages dropped since the last report and survives the end of an
	// episode until a host drains it. suppressed counts exact repeats folded into
	// an earlier report. Neither produces output of its own.
	overflow_hashes: [HARD_ERROR_OVERFLOW_TRACK_LIMIT]u64,
	overflow_tracked: int,
	overflow_saturated: bool,
	overflow_unreported: u64,
	overflow_unreported_saturated: bool,
	overflow_pending: bool,
	suppressed: u64,
	sink: Hard_Error_Sink_Proc,
	sink_data: rawptr,
}

// Hard_Error_Outcome is the shared result for hosts and tests.
Hard_Error_Outcome :: struct {
	// active is true while the latest completed description (or a callback since
	// it) recorded a hard error that no clean description has superseded.
	active: bool,
	// sequence counts hard errors recorded over the Runtime's lifetime.
	sequence: u64,
	// diagnostic is the most recent message, borrowed from the Runtime. It is
	// empty when active is false.
	diagnostic: string,
}

hard_error_outcome :: proc(rt: ^Runtime) -> Hard_Error_Outcome {
	if rt == nil { return {} }
	return Hard_Error_Outcome{active=rt.hard_error, sequence=rt.hard_errors.sequence, diagnostic=rt.diagnostic}
}

// hard_error_sequence is the lifetime count of recorded hard errors. A caller
// that wants "did a hard error occur during this step" compares it before and
// after.
hard_error_sequence :: proc(rt: ^Runtime) -> u64 {
	if rt == nil { return 0 }
	return rt.hard_errors.sequence
}

// hard_error_set_sink routes flushed reports to a host-owned destination such as
// a log, HUD, or test recorder. A sink receives reports in every build
// configuration; pass nil to return to the default standard-error output.
hard_error_set_sink :: proc(rt: ^Runtime, data: rawptr, sink: Hard_Error_Sink_Proc) {
	if rt == nil { return }
	rt.hard_errors.sink = sink
	rt.hard_errors.sink_data = data
}

// hard_error_record is called by append_diagnostic for every hard error.
@(private)
hard_error_record :: proc(rt: ^Runtime, message: string) {
	state := &rt.hard_errors
	state.sequence += 1
	hash := hash_string(message)
	for i in 0..<state.episode_count {
		if state.episode_hashes[i] == hash {
			state.suppressed += 1
			return
		}
	}
	for i in 0..<state.overflow_tracked {
		if state.overflow_hashes[i] == hash {
			state.suppressed += 1
			return
		}
	}
	// The episode limit and the queue capacity are separate bounds: a clean
	// description ends the episode but keeps reports no host has consumed yet, so
	// a new episode can begin while the queue is still full.
	if state.episode_count >= HARD_ERROR_EPISODE_LIMIT || state.queued_count >= len(state.queued) {
		hard_error_record_overflow(state, hash)
		return
	}
	state.episode_hashes[state.episode_count] = hash
	state.episode_count += 1
	state.queued[state.queued_count] = owned(message, rt.persistent_allocator)
	state.queued_count += 1
}

@(private)
hard_error_record_overflow :: proc(state: ^Hard_Error_State, hash: u64) {
	if state.overflow_tracked < len(state.overflow_hashes) {
		state.overflow_hashes[state.overflow_tracked] = hash
		state.overflow_tracked += 1
		state.overflow_unreported += 1
		state.overflow_pending = true
		return
	}
	// More overflow messages than are remembered. A message that is not
	// remembered cannot be told from one already counted, so counting it would
	// let a repeat inflate the total. Keep the count at the tracked lower bound
	// and ask for one report per episode so output stays bounded.
	if !state.overflow_saturated {
		state.overflow_saturated = true
		state.overflow_unreported_saturated = true
		state.overflow_pending = true
	}
}

// hard_error_frame_completed is called at the end of every application
// description. A description that recorded no hard error since the previous one
// clears the latched outcome and ends the error episode, so a later recurrence
// is reported again. Queued reports that no host consumed yet are kept.
@(private)
hard_error_frame_completed :: proc(rt: ^Runtime) {
	state := &rt.hard_errors
	if state.sequence != state.frame_end_sequence {
		state.frame_end_sequence = state.sequence
		return
	}
	if rt.hard_error {
		rt.hard_error = false
		if len(rt.diagnostic) > 0 { delete(rt.diagnostic, rt.persistent_allocator) }
		rt.diagnostic = ""
	}
	state.episode_count = 0
	state.overflow_tracked = 0
	state.overflow_saturated = false
	// Queued messages and the unreported overflow count stay pending until a host
	// drains them; only the per-episode deduplication state is cleared.
}

// hard_error_pending reports whether a host has anything left to report.
hard_error_pending :: proc(rt: ^Runtime) -> bool {
	return rt != nil && (rt.hard_errors.queued_count > 0 || rt.hard_errors.overflow_pending)
}

// hard_error_drain removes and returns every unreported message of the current
// episode, joined for a report. Each message starts with `header` on its own
// line when header is not empty. The string uses `allocator`; it is empty when
// nothing was pending. A trailing line says how many distinct messages did not
// fit the episode limit, once per episode.
hard_error_drain :: proc(rt: ^Runtime, header := "", allocator := context.allocator) -> (text: string, count: int) {
	if rt == nil || !hard_error_pending(rt) { return "", 0 }
	state := &rt.hard_errors
	sb := strings.builder_make(0, 256, allocator)
	for i in 0..<state.queued_count {
		if len(header) > 0 { fmt.sbprintf(&sb, "%s\n", header) }
		fmt.sbprintf(&sb, "%s\n", state.queued[i])
		delete(state.queued[i], rt.persistent_allocator)
		state.queued[i] = ""
		count += 1
	}
	state.queued_count = 0
	if state.overflow_pending {
		qualifier := "at least " if state.overflow_unreported_saturated else ""
		fmt.sbprintf(&sb, "%s%d further hard authoring errors were not shown; fix the ones above first.\n", qualifier, state.overflow_unreported)
		state.overflow_unreported = 0
		state.overflow_unreported_saturated = false
		state.overflow_pending = false
	}
	return strings.to_string(sb), count
}

// hard_error_flush delivers pending reports to the installed sink or, in
// development builds, to the platform's developer channel (standard error on
// native targets, the browser console on js), then forgets them. Hosts call it once
// after each completed description pass and when a callback may have recorded an
// error outside one. It does nothing when no error is pending.
hard_error_flush :: proc(rt: ^Runtime, host := "host") {
	if !hard_error_pending(rt) { return }
	header := trace_format(rt, "[alicorn] hard authoring error (%s)", host)
	text, _ := hard_error_drain(rt, header, rt.scratch_allocator)
	if len(text) == 0 { return }
	if rt.hard_errors.sink != nil {
		rt.hard_errors.sink(rt.hard_errors.sink_data, text)
		return
	}
	when HARD_ERROR_OUTPUT_ENABLED {
		hard_error_write_default(text)
	}
}

@(private)
hard_errors_destroy :: proc(rt: ^Runtime) {
	state := &rt.hard_errors
	for i in 0..<state.queued_count {
		if len(state.queued[i]) > 0 { delete(state.queued[i], rt.persistent_allocator) }
		state.queued[i] = ""
	}
	state.queued_count = 0
}
