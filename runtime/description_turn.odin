package alicorn

import "core:fmt"
import "core:strings"

// Description turns (#324).
//
// A host describes the application until nothing asks for another description,
// and at most DESCRIPTION_TURN_LIMIT complete times before it gives other work
// a chance. Every host runs the same loop:
//
//	description_turn_begin(rt, corrects)
//	for description_turn_next(rt) { ...describe...; description_turn_described(rt) }
//	description_turn_end(rt, "my host")
//
// A description that delivered input is discarded under
// .Correct_After_Interaction: what it described before the input is out of
// date, and the handler may have returned early or deleted what the rest of the
// description would show. end_frame drops its output before reconciliation, so
// it never reaches retained identity, layout, paint, or accessibility, and the
// host describes again from the updated application state.
//
// Requests to do something once survive: ui.after_frame, ui.motion,
// ui.initial_focus, scrolling into view, and restoring. The application may
// already have cleared the flag that made them. Everything else a description
// says is output, which the next description says again.
//
// Discards do not count toward the turn limit, because each one consumed input
// and input is finite. After DESCRIPTION_DISCARD_LIMIT in a row, input waits for
// one description, which is therefore complete, and delivery then continues.
// Neither number changes what an application sees.

DESCRIPTION_TURN_LIMIT :: 4
DESCRIPTION_DISCARD_LIMIT :: 8

// DESCRIPTION_LOG_LIMIT is how many of a turn's latest descriptions a report
// lists. The input that started the turn is kept separately.
DESCRIPTION_LOG_LIMIT :: 12

@(private)
Description_Log_Text :: struct {
	bytes: [72]u8,
	count: int,
}

@(private)
Description_Input :: struct {
	kind:  string,
	label: Description_Log_Text,
	site:  Source_Site,
}

@(private)
Description_Log_Entry :: struct {
	discarded:     bool,
	input:         Description_Input,
	asked:         Description_Log_Text, // why another description was requested
	callback:      Source_Site, // the after_frame registration that requested it
	hook:          bool, // on_after_frame requested it
}

@(private)
Description_Turn :: struct {
	corrects:          bool,
	open:              bool,
	laid_out:          int, // complete descriptions this turn
	pass_input:        u64, // interaction_consumption_sequence when this pass began
	described_input:   u64, // the same, when the host asked for this pass

	// Discarding.
	discards_in_a_row: int,
	carrying:          bool, // the previous description was discarded
	confirm:           bool, // this one follows a discard
	withholding:       bool, // input waits for the next description
	withheld:          bool, // some input did wait
	carried_callbacks: int,
	carried_motion:    int,
	carried_focus:     int,

	// Reporting.
	described:         int,
	first_input:       Description_Input,
	log:               [DESCRIPTION_LOG_LIMIT]Description_Log_Entry,
	invalidated_at_end: bool,
	settled_once:      bool,
	settled_frame:     u64,
	reported:          bool,
}

description_turn_begin :: proc(rt: ^Runtime, corrects: bool) {
	turn := &rt.description_turn
	turn.corrects = corrects
	turn.open = true
	turn.laid_out = 0
	turn.described = 0
	turn.first_input = {}
}

// description_turn_next reports whether the host should describe now.
description_turn_next :: proc(rt: ^Runtime) -> bool {
	if !rt.invalidated || rt.description_turn.laid_out >= DESCRIPTION_TURN_LIMIT { return false }
	rt.description_turn.described_input = rt.interaction_consumption_sequence
	return true
}

// description_turn_described follows each description. Input consumed outside
// the description itself, such as a notice action read after layout, still
// deserves one that reflects it.
description_turn_described :: proc(rt: ^Runtime) {
	turn := &rt.description_turn
	if turn.carrying { return }
	turn.laid_out += 1
	if turn.corrects && rt.interaction_consumption_sequence != turn.described_input && !rt.invalidated {
		invalidate_window(rt, "corrective description after consumed interaction")
	}
}

// description_turn_end closes the turn and reports whether it settled. A turn
// that ran out is reported to the host's development output once, until the
// window settles again. Pass report=false to read description_turn_report
// instead.
description_turn_end :: proc(rt: ^Runtime, host := "host", report := true) -> (settled: bool) {
	turn := &rt.description_turn
	turn.open = false
	turn.corrects = false
	if !rt.invalidated {
		turn.settled_once = true
		turn.settled_frame = rt.stats.frames_built
		turn.reported = false
		return true
	}
	if turn.laid_out < DESCRIPTION_TURN_LIMIT { return false }
	rt.stats.description_turn_limit_hits += 1
	if !report || turn.reported { return false }
	turn.reported = true
	if rt.hard_errors.sink == nil && !HARD_ERROR_OUTPUT_ENABLED { return false }
	text := description_turn_report(rt, rt.scratch_allocator)
	text = trace_format(rt, "[alicorn] interface did not settle (%s)\n%s", host, text)
	if rt.hard_errors.sink != nil {
		rt.hard_errors.sink(rt.hard_errors.sink_data, text)
		return false
	}
	when HARD_ERROR_OUTPUT_ENABLED { hard_error_write_default(text) }
	return false
}

// description_hook_end follows every on_after_frame call. The
// hook may have changed application state, so after a discarded description its
// changes get one more, exactly as ui.after_frame work does.
description_hook_end :: proc(rt: ^Runtime) {
	turn := &rt.description_turn
	if turn.described > 0 && rt.invalidated && !turn.invalidated_at_end { description_log_last(turn).hook = true }
	if turn.confirm { description_confirm(rt) }
}

// description_turn_report explains a turn that ran out of descriptions.
description_turn_report :: proc(rt: ^Runtime, allocator := context.allocator) -> string {
	turn := &rt.description_turn
	sb := strings.builder_make(0, 1024, allocator)
	fmt.sbprintf(&sb, "The app asked for another description after each of %d complete ones, so Alicorn stopped. It continues on the next frame.\n", turn.laid_out)
	if len(turn.first_input.kind) > 0 {
		fmt.sbprint(&sb, "Started by: "); description_write_input(&sb, &turn.first_input); fmt.sbprint(&sb, "\n")
	} else {
		fmt.sbprint(&sb, "Started by: no input\n")
	}
	first := max(turn.described-DESCRIPTION_LOG_LIMIT, 0)
	if first > 0 { fmt.sbprintf(&sb, "  (%d earlier descriptions not listed)\n", first) }
	for index in first..<turn.described {
		entry := &turn.log[index%DESCRIPTION_LOG_LIMIT]
		if entry.discarded {
			fmt.sbprintf(&sb, "  %d. discarded, because it delivered input: ", index+1)
			description_write_input(&sb, &entry.input)
			fmt.sbprint(&sb, "\n")
			continue
		}
		fmt.sbprintf(&sb, "  %d. complete; ", index+1)
		asked := &entry.asked
		if index == turn.described-1 { description_log_text(asked, rt.last_invalidation_reason) }
		switch {
		case entry.callback.line != 0:
			fmt.sbprintf(&sb, "the ui.after_frame callback scheduled at %s:%d asked again", entry.callback.file, entry.callback.line)
		case entry.hook:
			fmt.sbprint(&sb, "on_after_frame asked again")
		case:
			fmt.sbprint(&sb, "another was requested")
		}
		fmt.sbprintf(&sb, ": %s\n", string(asked.bytes[:asked.count]))
	}
	if turn.settled_once {
		fmt.sbprintf(&sb, "This window last settled %d descriptions ago.\n", rt.stats.frames_built-turn.settled_frame)
	} else {
		fmt.sbprint(&sb, "This window has never settled.\n")
	}
	fmt.sbprint(&sb, "Suggestion: ask for an update only when something changed, not in every description or callback.\n")
	return strings.to_string(sb)
}

// input_waits reports that input which is ready must wait for the next
// description. Call it only when there is input to deliver.
@(private)
input_waits :: proc(rt: ^Runtime) -> bool {
	if !rt.description_turn.withholding { return false }
	rt.description_turn.withheld = true
	return true
}

// description_doomed reports that the open description has delivered input, so
// its output will not be used.
@(private)
description_doomed :: proc(rt: ^Runtime) -> bool {
	return rt.frame_open && rt.description_turn.corrects &&
		rt.interaction_consumption_sequence != rt.description_turn.pass_input
}

// description_begin runs in begin_frame, before per-description state is
// cleared, and reports whether one-shot requests are carried over.
@(private)
description_begin :: proc(rt: ^Runtime) -> (carry: bool) {
	turn := &rt.description_turn
	turn.pass_input = rt.interaction_consumption_sequence
	carry = turn.carrying
	turn.carrying = false
	turn.confirm = carry
	turn.withholding = turn.corrects && turn.discards_in_a_row >= DESCRIPTION_DISCARD_LIMIT
	turn.withheld = false
	if !carry { turn.carried_callbacks, turn.carried_motion, turn.carried_focus = 0, 0, 0 }
	if turn.open {
		if turn.described > 0 { description_log_text(&description_log_last(turn).asked, rt.last_invalidation_reason) }
		turn.described += 1
		description_log_last(turn)^ = {}
	}
	return
}

// description_discard drops the open description instead of reconciling it.
@(private)
description_discard :: proc(rt: ^Runtime) {
	turn := &rt.description_turn
	turn.discards_in_a_row += 1
	turn.carrying = true
	rt.stats.descriptions_discarded += 1
	if turn.described > 0 { description_log_last(turn).discarded = true }
	clear(&rt.pending)
	clear(&rt.pending_interaction_scopes)
	clear(&rt.style_scope_stack)
	clear(&rt.adaptive_description_scopes)
	style_environment_reset(rt)
	turn.carried_callbacks = len(rt.interaction_after_frame)
	for &callback in rt.interaction_after_frame { callback.repeated = false }
	turn.carried_motion = len(rt.motion_intent_requests)
	turn.carried_focus = len(rt.modal_initial_focus_requests)
	if rt.motion_continuity != nil {
		for _, &scope in rt.motion_continuity.scopes { scope.declared = false }
	}
	rt.interaction_current_event_owner = 0
	rt.interaction_current_event = {}
	rt.interaction_current_event_valid = false
	rt.interaction_current_pointer_capture_sequence = 0
	// Virtual rows were written to retained semantics while describing.
	rt.semantic_collection_prune_pending = true
	rt.frame_open = false
	invalidate_window(rt, "description repeated after consumed interaction")
	note_pending_work_cause(rt, rt.frame_cause)
	rt.frame_cause = {}
	record_trace(rt, .Reconcile, 0, "description discarded after it delivered input")
	perf_finish_description(rt)
}

// description_complete runs at the end of a frame that was laid out.
// callbacks_ran is whether ui.after_frame work followed it: that work may have
// changed application state, and the description that would have shown the
// change was the one discarded.
@(private)
description_complete :: proc(rt: ^Runtime, callbacks_ran: bool) {
	turn := &rt.description_turn
	turn.discards_in_a_row = 0
	if turn.withheld && !rt.invalidated { invalidate_window(rt, "input waited for a complete description") }
	if callbacks_ran && turn.confirm { description_confirm(rt) }
	turn.invalidated_at_end = rt.invalidated
}

@(private="file")
description_confirm :: proc(rt: ^Runtime) {
	rt.description_turn.confirm = false
	if !rt.invalidated { invalidate_window(rt, "description after deferred work that followed input") }
}

@(private)
description_log_last :: proc(turn: ^Description_Turn) -> ^Description_Log_Entry {
	return &turn.log[(turn.described-1)%DESCRIPTION_LOG_LIMIT]
}

// description_log_input remembers the first input a description delivered.
@(private)
description_log_input :: proc(rt: ^Runtime, owner: Node_ID, kind: string) {
	turn := &rt.description_turn
	if !turn.open || turn.described == 0 { return }
	entry := description_log_last(turn)
	if len(entry.input.kind) > 0 { return }
	entry.input.kind = kind
	if node, found := rt.nodes[owner]; found && node != nil {
		entry.input.site = node.site
		description_log_text(&entry.input.label, node.label if len(node.label) > 0 else node.key)
	}
	if len(turn.first_input.kind) == 0 { turn.first_input = entry.input }
}

@(private)
description_log_callback :: proc(rt: ^Runtime, source: Source_Site) {
	turn := &rt.description_turn
	if turn.open && turn.described > 0 { description_log_last(turn).callback = source }
}

@(private="file")
description_log_text :: proc(destination: ^Description_Log_Text, value: string) {
	destination.count = copy(destination.bytes[:], value)
	// Do not end inside a UTF-8 sequence.
	if destination.count < len(value) {
		for destination.count > 0 && value[destination.count]&0xC0 == 0x80 { destination.count -= 1 }
	}
}

@(private="file")
description_write_input :: proc(sb: ^strings.Builder, input: ^Description_Input) {
	fmt.sbprint(sb, input.kind)
	if input.label.count > 0 { fmt.sbprintf(sb, " \"%s\"", string(input.label.bytes[:input.label.count])) }
	if input.site.line != 0 { fmt.sbprintf(sb, " (%s:%d)", input.site.file, input.site.line) }
}
