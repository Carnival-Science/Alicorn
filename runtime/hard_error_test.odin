#+build !js
package alicorn

import "core:fmt"
import "core:strings"
import "core:testing"

// Issue #301: hard authoring errors reach hosts and tests through one bounded,
// deduplicated outcome, and a clean description clears it.

Hard_Error_Test_Sink :: struct {
	reports: int,
	text: strings.Builder,
}

hard_error_test_sink_proc :: proc(data: rawptr, text: string) {
	sink := cast(^Hard_Error_Test_Sink)data
	sink.reports += 1
	strings.write_string(&sink.text, text)
}

hard_error_test_sink_new :: proc() -> ^Hard_Error_Test_Sink {
	sink := new(Hard_Error_Test_Sink)
	sink.text = strings.builder_make()
	return sink
}

hard_error_test_sink_open :: proc(rt: ^Runtime) -> ^Hard_Error_Test_Sink {
	sink := hard_error_test_sink_new()
	hard_error_set_sink(rt, sink, hard_error_test_sink_proc)
	return sink
}

hard_error_test_sink_close :: proc(sink: ^Hard_Error_Test_Sink) {
	strings.builder_destroy(&sink.text)
	free(sink)
}

hard_error_test_button_helper :: proc(ui: ^UI, label: string) -> bool {
	return button(ui, label)
}

hard_error_test_keyed_helper :: proc(ui: ^UI, label: string) -> bool {
	return button(ui, label, key=key_string("same"))
}

// hard_error_test_frame describes one frame. kind selects the authoring mistake:
// 0 valid, 1 unkeyed loop, 2 helper called twice, 3 duplicate explicit key.
hard_error_test_frame :: proc(rt: ^Runtime, kind: int, count := 3) -> (buttons: int) {
	invalidate_root(rt, "hard error test frame")
	ui, build := begin_frame(rt)
	if !build { return 0 }
	container_begin(&ui, .Root, key=key_string("hard-error-root"), style=layout_style(.Column, width=300, height=200))
	switch kind {
	case 0:
		for i in 0..<count {
			_ = button(&ui, fmt.tprintf("Item %d", i), key=u64(i + 1))
		}
	case 1:
		for i in 0..<count {
			_ = button(&ui, fmt.tprintf("Item %d", i))
		}
	case 2:
		_ = hard_error_test_button_helper(&ui, "Autosave")
		_ = hard_error_test_button_helper(&ui, "Spellcheck")
	case 3:
		_ = hard_error_test_keyed_helper(&ui, "One")
		_ = hard_error_test_keyed_helper(&ui, "Two")
	}
	container_end(&ui)
	end_frame(&ui)
	for id in rt.order {
		if node, found := rt.nodes[id]; found && node.kind == .Button { buttons += 1 }
	}
	return
}

@(test)
test_unkeyed_loop_is_a_latched_hard_error_with_one_surviving_widget :: proc(t: ^testing.T) {
	rt := new_runtime(Rect{0, 0, 300, 200})
	defer destroy_runtime(&rt)
	survivors := hard_error_test_frame(&rt, 1)
	testing.expect_value(t, survivors, 1)
	outcome := hard_error_outcome(&rt)
	testing.expect(t, outcome.active && outcome.sequence >= 2 && strings.contains(outcome.diagnostic, "Repeated widget identity"),
		"an unkeyed loop must latch an actionable identity diagnostic")
	testing.expect(t, strings.contains(outcome.diagnostic, "key=item.id") && strings.contains(outcome.diagnostic, "first declaration:"),
		"the diagnostic must name the repair and both declarations")
}

@(test)
test_helper_called_twice_and_duplicate_key_are_hard_errors :: proc(t: ^testing.T) {
	rt := new_runtime(Rect{0, 0, 300, 200})
	defer destroy_runtime(&rt)
	testing.expect_value(t, hard_error_test_frame(&rt, 2), 1)
	testing.expect(t, rt.hard_error && strings.contains(rt.diagnostic, "same call site"), "a helper called twice must be diagnosed")
	testing.expect_value(t, hard_error_test_frame(&rt, 3), 1)
	testing.expect(t, rt.hard_error && strings.contains(rt.diagnostic, "same explicit key"), "a duplicate explicit key must be diagnosed")
}

@(test)
test_distinct_keys_are_valid_and_clear_the_latched_error :: proc(t: ^testing.T) {
	rt := new_runtime(Rect{0, 0, 300, 200})
	defer destroy_runtime(&rt)
	testing.expect_value(t, hard_error_test_frame(&rt, 0), 3)
	testing.expect(t, !rt.hard_error && len(rt.diagnostic) == 0 && hard_error_sequence(&rt) == 0,
		"stable distinct keys must not record any hard error")
	_ = hard_error_test_frame(&rt, 1)
	testing.expect(t, rt.hard_error, "the collision introduced after the initial mount must latch")
	testing.expect_value(t, hard_error_test_frame(&rt, 0), 3)
	testing.expect(t, !rt.hard_error && len(rt.diagnostic) == 0,
		"repairing the collision must clear the latched outcome and leave all three widgets")
	outcome := hard_error_outcome(&rt)
	testing.expect(t, !outcome.active && outcome.diagnostic == "" && outcome.sequence > 0,
		"the lifetime sequence survives recovery so callers can still see that errors occurred")
}

@(test)
test_hosts_report_once_per_episode_and_again_after_recovery :: proc(t: ^testing.T) {
	rt := new_runtime(Rect{0, 0, 300, 200})
	defer destroy_runtime(&rt)
	sink := hard_error_test_sink_open(&rt)
	defer hard_error_test_sink_close(sink)

	_ = hard_error_test_frame(&rt, 2)
	hard_error_flush(&rt, "test host")
	testing.expect_value(t, sink.reports, 1)
	first_report := strings.clone(strings.to_string(sink.text))
	defer delete(first_report)
	testing.expect(t, strings.contains(first_report, "[alicorn] hard authoring error (test host)") &&
		strings.contains(first_report, "Repeated widget identity"),
		"the report names the host and carries the structured diagnostic")

	// The same broken description rebuilt on many frames is one episode.
	sequence_after_first := hard_error_sequence(&rt)
	for _ in 0..<50 {
		_ = hard_error_test_frame(&rt, 2)
		hard_error_flush(&rt, "test host")
	}
	testing.expect(t, hard_error_sequence(&rt) > sequence_after_first, "every bad frame still counts as an event")
	testing.expect_value(t, sink.reports, 1)
	testing.expect(t, rt.hard_errors.suppressed >= 50, "exact repeats are folded rather than reported")
	testing.expect(t, rt.hard_errors.queued_count == 0 && !hard_error_pending(&rt), "nothing queues without growth")

	// A different mistake while the first persists is a new distinct report.
	_ = hard_error_test_frame(&rt, 3)
	hard_error_flush(&rt, "test host")
	testing.expect_value(t, sink.reports, 2)

	// Recovery ends the episode; a later recurrence is reported again.
	_ = hard_error_test_frame(&rt, 0)
	testing.expect(t, !rt.hard_error && rt.hard_errors.episode_count == 0, "a clean frame ends the episode")
	hard_error_flush(&rt, "test host")
	testing.expect_value(t, sink.reports, 2)
	_ = hard_error_test_frame(&rt, 2)
	hard_error_flush(&rt, "test host")
	testing.expect_value(t, sink.reports, 3)
}

@(test)
test_distinct_errors_per_episode_are_bounded :: proc(t: ^testing.T) {
	rt := new_runtime(Rect{0, 0, 300, 200})
	defer destroy_runtime(&rt)
	sink := hard_error_test_sink_open(&rt)
	defer hard_error_test_sink_close(sink)
	for i in 0..<(HARD_ERROR_EPISODE_LIMIT + 5) {
		append_diagnostic(&rt, fmt.tprintf("synthetic hard error %d", i))
	}
	hard_error_flush(&rt, "test host")
	testing.expect_value(t, sink.reports, 1)
	text := strings.to_string(sink.text)
	testing.expect_value(t, strings.count(text, "[alicorn] hard authoring error"), HARD_ERROR_EPISODE_LIMIT)
	testing.expect(t, strings.contains(text, "5 further hard authoring errors"),
		"the overflow is summarized once instead of printed")
	testing.expect_value(t, rt.hard_errors.queued_count, 0)
	// More distinct errors in the same episode produce no further output.
	for i in 100..<120 { append_diagnostic(&rt, fmt.tprintf("synthetic hard error %d", i)) }
	hard_error_flush(&rt, "test host")
	testing.expect(t, sink.reports == 2 && strings.count(strings.to_string(sink.text), "[alicorn] hard authoring error") == HARD_ERROR_EPISODE_LIMIT,
		"no new messages are queued after the episode limit; only the overflow count changes")
}

// A clean description ends the episode but keeps reports no host consumed, so a
// second episode can begin while the queue is still full. It must overflow into
// the count, not past the end of the queue.
@(test)
test_new_episode_before_drain_cannot_overrun_the_queue :: proc(t: ^testing.T) {
	rt := new_runtime(Rect{0, 0, 300, 200})
	defer destroy_runtime(&rt)
	for i in 0..<HARD_ERROR_EPISODE_LIMIT {
		append_diagnostic(&rt, fmt.tprintf("first episode error %d", i))
	}
	testing.expect_value(t, rt.hard_errors.queued_count, HARD_ERROR_EPISODE_LIMIT)
	// Two completed descriptions without a new error: the first only records the
	// sequence, the second is clean and resets the episode (nothing was drained).
	hard_error_frame_completed(&rt)
	hard_error_frame_completed(&rt)
	testing.expect_value(t, rt.hard_errors.episode_count, 0)
	testing.expect_value(t, rt.hard_errors.queued_count, HARD_ERROR_EPISODE_LIMIT)
	for i in 0..<3 {
		append_diagnostic(&rt, fmt.tprintf("second episode error %d", i))
	}
	testing.expect(t, rt.hard_errors.queued_count <= len(rt.hard_errors.queued), "the queue never exceeds its capacity")
	text, count := hard_error_drain(&rt, "[host]", context.temp_allocator)
	testing.expect_value(t, count, HARD_ERROR_EPISODE_LIMIT)
	testing.expect(t, strings.contains(text, "3 further hard authoring errors were not shown"),
		"the second episode's errors are counted as overflow, once each")
	testing.expect(t, !hard_error_pending(&rt), "draining empties both the queue and the overflow report")
	// With the queue empty a later episode is queued normally again.
	hard_error_frame_completed(&rt)
	hard_error_frame_completed(&rt)
	append_diagnostic(&rt, "third episode error")
	testing.expect_value(t, rt.hard_errors.queued_count, 1)
}

@(test)
test_repeated_overflow_errors_are_counted_once_and_bounded :: proc(t: ^testing.T) {
	rt := new_runtime(Rect{0, 0, 300, 200})
	defer destroy_runtime(&rt)
	for i in 0..<HARD_ERROR_EPISODE_LIMIT { append_diagnostic(&rt, fmt.tprintf("kept %d", i)) }
	// The same two over-limit mistakes repeat across several descriptions.
	for _ in 0..<10 {
		append_diagnostic(&rt, "over limit A")
		append_diagnostic(&rt, "over limit B")
		hard_error_frame_completed(&rt)
	}
	text, _ := hard_error_drain(&rt, "", context.temp_allocator)
	testing.expect(t, strings.contains(text, "2 further hard authoring errors"),
		"a repeated over-limit message is one distinct error, not one per occurrence")

	// More distinct over-limit messages than are remembered saturate the count:
	// it becomes a lower bound and asks for one more report, not one per message.
	for i in 0..<(HARD_ERROR_OVERFLOW_TRACK_LIMIT + 20) {
		append_diagnostic(&rt, fmt.tprintf("flood %d", i))
	}
	testing.expect(t, rt.hard_errors.overflow_saturated, "tracking saturates at its fixed bound")
	text, _ = hard_error_drain(&rt, "", context.temp_allocator)
	testing.expect(t, strings.contains(text, "at least "), "a saturated count is reported as a lower bound")
	testing.expect_value(t, strings.count(text, "further hard authoring errors"), 1)
	// Two of the 32 tracked slots already hold "over limit A" and "over limit B"
	// from the first part of the test, so the flood adds the remaining 30.
	testing.expect(t, strings.contains(text, fmt.tprintf("at least %d further", HARD_ERROR_OVERFLOW_TRACK_LIMIT - 2)),
		"the saturated count is the tracked lower bound, not inflated by untracked repeats")
	for i in 0..<20 { append_diagnostic(&rt, fmt.tprintf("later flood %d", i)) }
	testing.expect(t, !hard_error_pending(&rt), "further overflow after saturation adds no more reports this episode")
}

@(test)
test_valid_frames_do_not_allocate_or_report :: proc(t: ^testing.T) {
	stats := Runtime_Allocation_Stats{}
	rt := new_runtime(Rect{0, 0, 300, 200}, Runtime_Config{allocation_stats=&stats})
	defer destroy_runtime(&rt)
	sink := hard_error_test_sink_open(&rt)
	defer hard_error_test_sink_close(sink)
	for _ in 0..<10 {
		_ = hard_error_test_frame(&rt, 0)
		hard_error_flush(&rt, "test host")
	}
	testing.expect_value(t, sink.reports, 0)
	testing.expect(t, hard_error_sequence(&rt) == 0 && !hard_error_pending(&rt) && !rt.hard_error,
		"valid frames never touch the hard-error counters")
	// The valid-frame bookkeeping itself performs no persistent or scratch
	// allocation: only the two counters are compared and nothing is queued.
	allocs, scratch := stats.persistent_alloc_calls, stats.scratch_alloc_calls
	for _ in 0..<1000 {
		hard_error_frame_completed(&rt)
		hard_error_flush(&rt, "test host")
	}
	testing.expect_value(t, stats.persistent_alloc_calls, allocs)
	testing.expect_value(t, stats.scratch_alloc_calls, scratch)
	// Idle behavior is unchanged: nothing is invalidated, so no frame begins.
	_, build := begin_frame(&rt)
	testing.expect(t, !build, "a valid description settles to idle")
}

@(test)
test_callback_errors_outside_a_description_are_reported_and_latched :: proc(t: ^testing.T) {
	rt := new_runtime(Rect{0, 0, 300, 200})
	defer destroy_runtime(&rt)
	sink := hard_error_test_sink_open(&rt)
	defer hard_error_test_sink_close(sink)
	_ = hard_error_test_frame(&rt, 0)
	invalidate_region(&rt, "no-such-region", 1)
	testing.expect(t, rt.hard_error && hard_error_pending(&rt), "an error between descriptions is recorded")
	hard_error_flush(&rt, "test host")
	testing.expect(t, sink.reports == 1 && strings.contains(strings.to_string(sink.text), "no-such-region"),
		"a host reports it at its next safe point even though no description follows")
	// The next description is not clean: the error happened since the last one.
	_ = hard_error_test_frame(&rt, 0)
	testing.expect(t, rt.hard_error, "the error stays latched through the description that followed it")
	_ = hard_error_test_frame(&rt, 0)
	testing.expect(t, !rt.hard_error, "and clears at the next description that has none")
}

@(test)
test_drain_returns_messages_without_headers_for_test_harnesses :: proc(t: ^testing.T) {
	rt := new_runtime(Rect{0, 0, 300, 200})
	defer destroy_runtime(&rt)
	_ = hard_error_test_frame(&rt, 2)
	text, count := hard_error_drain(&rt)
	defer delete(text)
	testing.expect(t, count == 1 && strings.contains(text, "Repeated widget identity") && !strings.contains(text, "[alicorn]"),
		"drain gives the raw messages, one per distinct diagnostic")
	text2, count2 := hard_error_drain(&rt)
	testing.expect(t, count2 == 0 && text2 == "", "a second drain finds nothing")
}

// A hosted runtime reports through the same flush: SDL3 WebGPU, browser, and
// plugin hosts all drive hosted_runtime_step.
Hosted_Hard_Error_App :: struct {
	broken: bool,
	sink: ^Hard_Error_Test_Sink,
}

hosted_hard_error_initialize :: proc(data: rawptr, rt: ^Runtime) {
	app := cast(^Hosted_Hard_Error_App)data
	hard_error_set_sink(rt, app.sink, hard_error_test_sink_proc)
}

hosted_hard_error_post_wake :: proc(data: rawptr) -> bool { return true }

hosted_hard_error_runtime :: proc(host: ^Hosted_Runtime) -> ^Runtime {
	state, _ := hosted_runtime_get_state(host)
	return &state.runtime
}

hosted_hard_error_render :: proc(data: rawptr, ui: ^UI, _width, _height: int, _dpi: f32) {
	app := cast(^Hosted_Hard_Error_App)data
	root := container_begin(ui, .Root, key="hosted-hard-error-root", style=layout_style(.Column, width=300, height=200))
	if root == 0 { return }
	if app.broken {
		_ = hard_error_test_button_helper(ui, "Autosave")
		_ = hard_error_test_button_helper(ui, "Spellcheck")
	} else {
		_ = button(ui, "Autosave", key=u64(1))
	}
	container_end(ui)
}

@(test)
test_hosted_runtime_step_reports_hard_errors_once_per_episode :: proc(t: ^testing.T) {
	sink := hard_error_test_sink_new()
	defer hard_error_test_sink_close(sink)
	app := Hosted_Hard_Error_App{broken=true, sink=sink}
	host: Hosted_Runtime
	status := hosted_runtime_init(&host, Hosted_Runtime_Config{
		state=rawptr(&app),
		logical_width=300, logical_height=200, pixel_width=300, pixel_height=200, dpi_scale=1,
		render=hosted_hard_error_render,
		post_wake=hosted_hard_error_post_wake,
		on_initialize=hosted_hard_error_initialize,
	})
	if !testing.expect_value(t, status, Hosted_Runtime_Status.Ok) { return }
	defer hosted_runtime_destroy(&host)
	now := u64(1)
	_ = hosted_runtime_step(&host, now)
	testing.expect_value(t, sink.reports, 1)
	testing.expect(t, strings.contains(strings.to_string(sink.text), "[alicorn] hard authoring error (hosted runtime)") &&
		strings.contains(strings.to_string(sink.text), "Repeated widget identity"),
		"the first broken description reaches the host output")
	for _ in 0..<20 {
		now += 1
		invalidate_root(hosted_hard_error_runtime(&host), "rebuild the broken description")
		_ = hosted_runtime_step(&host, now)
	}
	testing.expect_value(t, sink.reports, 1)
	app.broken = false
	now += 1
	invalidate_root(hosted_hard_error_runtime(&host), "repair")
	_ = hosted_runtime_step(&host, now)
	app.broken = true
	now += 1
	invalidate_root(hosted_hard_error_runtime(&host), "recur")
	_ = hosted_runtime_step(&host, now)
	testing.expect_value(t, sink.reports, 2)
}
