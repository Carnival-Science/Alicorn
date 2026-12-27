package testui

// Repeating wake checks. A description that calls ui.schedule_after every time
// arms the wake, the wake describes, and the window never sleeps. The stale
// description check already describes a settled application once more with no
// input. If that description arms a wake, so will the one after the wake. No
// time passes and no callback runs, so the check cannot disturb a test.
//
// It does not see a callback that arms its own next wake. That is how a clock or
// a poll is meant to be written, and only the author knows when it should stop.

import "core:fmt"
import "core:strings"
import alicorn "alicorn:runtime"

// WAKE_NOT_ARMED marks a deadline the description did not set. A real one is at
// most SCHEDULED_WAKE_MAX_U64, so the mark is not a time a host can reach.
@(private="file")
WAKE_NOT_ARMED :: alicorn.SCHEDULED_WAKE_MAX_U64-1

@(private)
Wake_Watch :: struct {
	before: alicorn.Scheduled_Wake_State,
}

// wake_watch_begin marks the deadlines that are waiting, so that arming one again
// for the same time still shows.
@(private)
wake_watch_begin :: proc(window: ^Headless_Window) -> (watch: Wake_Watch) {
	scheduled := &window.hosted.state.scheduled
	watch.before = scheduled^
	for &deadline in scheduled.deadlines_ns { deadline = WAKE_NOT_ARMED }
	return
}

// wake_watch_end puts back the deadlines that were left alone and returns the
// classes the description armed.
@(private)
wake_watch_end :: proc(window: ^Headless_Window, watch: Wake_Watch) -> (armed: bit_set[alicorn.Scheduled_Wake_Class]) {
	scheduled := &window.hosted.state.scheduled
	for class in alicorn.Scheduled_Wake_Class {
		index := alicorn.scheduled_wake_class_index(class)
		if scheduled.deadlines_ns[index] == WAKE_NOT_ARMED {
			scheduled.deadlines_ns[index] = watch.before.deadlines_ns[index]
		} else if scheduled.pending[index] {
			armed += {class}
		}
	}
	return
}

// wake_report_record fails the turn for a wake that describing armed, once until
// a description stops arming it.
@(private)
wake_report_record :: proc(
	handle: ^Test_Handle($T),
	window: ^Headless_Window,
	armed: bit_set[alicorn.Scheduled_Wake_Class],
	input: Input_Kind,
	place: string,
) -> Status {
	// Only a wake that describes again can repeat.
	repeats := armed
	if window.config.on_scheduled_wake == nil || window.config.wake_update_policy != .Invalidate_Root { repeats = {} }
	fresh := repeats-window.repeating_wakes
	window.repeating_wakes = repeats
	if fresh == {} { return .Ok }

	event := stale_event_name(handle, input)
	if place != "" { event = fmt.tprintf("%s, in %s", event, place) }
	text := strings.builder_make(handle.allocator)
	fmt.sbprintf(&text, "Alicorn: describing the application arms a wake every time\n  after: %s\n\n", event)
	for class in fresh {
		deadline := window.hosted.state.scheduled.deadlines_ns[alicorn.scheduled_wake_class_index(class)]
		wait := deadline-window.app.now_ns if deadline > window.app.now_ns else 0
		fmt.sbprintf(&text, "  ui.schedule_after(.%v, %v ms) ran while describing, with no input\n", class, f64(wait)/1e6)
	}
	strings.write_string(&text, `
  The wake describes again, which arms the next one, so the window does not sleep.
  Every other description puts the wake off, so it may also never run.
  Arm it where the need begins: in the handler, in on_start, or again from
  on_scheduled_wake.
`)
	if len(handle.stale_text) > 0 { delete(handle.stale_text, handle.allocator) }
	handle.stale_text = strings.to_string(text)
	handle.last_turn.message = strings.trim_space(fmt.tprintf("%s %s", handle.stale_text, handle.last_turn.message))
	return .Repeating_Wake
}
