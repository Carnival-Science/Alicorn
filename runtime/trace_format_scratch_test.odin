#+build !js
package alicorn

import "core:mem"
import "core:strings"
import "core:testing"

Trace_Format_Test_Ambient_Temp :: struct {
	arena:    mem.Dynamic_Arena,
	tracking: mem.Tracking_Allocator,
	previous: mem.Allocator,
}

// Models the application thread's default temporary allocator: a growing
// thread-local arena whose individual frees are ignored, so anything formatted
// through context.temp_allocator accumulates for the process lifetime.
trace_format_test_ambient_temp_begin :: proc(state: ^Trace_Format_Test_Ambient_Temp) -> (previous, temporary: mem.Allocator) {
	mem.dynamic_arena_init(
		&state.arena,
		block_allocator=context.allocator,
		array_allocator=context.allocator,
	)
	mem.tracking_allocator_init(
		&state.tracking,
		mem.dynamic_arena_allocator(&state.arena),
		context.allocator,
	)
	state.previous = context.temp_allocator
	return state.previous, mem.tracking_allocator(&state.tracking)
}

trace_format_test_ambient_temp_destroy :: proc(state: ^Trace_Format_Test_Ambient_Temp) {
	mem.tracking_allocator_destroy(&state.tracking)
	mem.dynamic_arena_destroy(&state.arena)
	state^ = {}
}

trace_format_test_describe_cycle :: proc(ui: ^UI, width: f32) {
	container_begin(ui, .Root, key=key_string("trace-format-test-root"),
		style=layout_style(.Column, width=width, height=180, gap=4))
	// Auto-width child stretched by the Column receives a new exact width
	// constraint each cycle, forcing measure-cache reasons to be formatted.
	container_begin(ui, .Container, key=key_string("trace-format-test-stretch"),
		style=layout_style(.Column, height=40))
	container_end(ui)
	// Fit-content container emits deferred structured invalidation reasons when
	// the trace is inspected.
	container_begin(ui, .Container, key=key_string("trace-format-test-fit"),
		style=layout_style(.Column, width=-1, height=LAYOUT_SIZE_FIT_CONTENT, padding=4, gap=4))
	container_begin(ui, .Container, key=key_string("trace-format-test-fit-child"),
		style=layout_style(.Column, height=24))
	container_end(ui)
	container_end(ui)
	// Fixed Row children exceed or leave unused space as the root width changes,
	// producing formatted layout allocation traces.
	container_begin(ui, .Container, key=key_string("trace-format-test-row"),
		style=layout_style(.Row, width=-1, height=40))
	container_begin(ui, .Container, key=key_string("trace-format-test-fixed-a"),
		style=layout_style(.Column, width=120, height=30))
	container_end(ui)
	container_begin(ui, .Container, key=key_string("trace-format-test-fixed-b"),
		style=layout_style(.Column, width=120, height=30))
	container_end(ui)
	container_end(ui)
	container_end(ui)
}

@(test)
test_layout_trace_formatting_does_not_touch_thread_temp_allocator :: proc(t: ^testing.T) {
	rt := new_runtime(Rect{0, 0, 360, 240}, Runtime_Config{trace_capacity=128})
	defer destroy_runtime(&rt)

	ambient: Trace_Format_Test_Ambient_Temp
	previous_temp, ambient_temp := trace_format_test_ambient_temp_begin(&ambient)
	context.temp_allocator = ambient_temp
	defer {
		context.temp_allocator = previous_temp
		trace_format_test_ambient_temp_destroy(&ambient)
	}

	sentinel := make([]u8, 128, context.temp_allocator)
	for index in 0..<len(sentinel) { sentinel[index] = u8(index*5+1) }
	ambient_allocations := ambient.tracking.total_allocation_count
	ambient_live := ambient.tracking.current_memory_allocated
	scratch_calls_before := rt.allocation_stats.scratch_alloc_calls
	widths := [3]f32{90, 280, 170}
	saw_measure_reason := false
	saw_layout_reason := false
	saw_deferred_reason := false
	failed_cycle := -1
	failed_allocations: i64 = 0
	failed_live: i64 = 0

	for cycle in 0..<24 {
		invalidate_root(&rt, "trace format scratch regression")
		ui, build := begin_frame(&rt)
		if !build {
			failed_cycle = cycle
			break
		}
		trace_format_test_describe_cycle(&ui, widths[cycle%len(widths)])
		end_frame(&ui)

		events := trace_snapshot(&rt)
		for event in events {
			if strings.contains(event.reason, "measure cache miss:") { saw_measure_reason = true }
			if strings.contains(event.reason, "allocation overflow") || strings.contains(event.reason, "allocation leaves") {
				saw_layout_reason = true
			}
			if strings.contains(event.reason, "layout invalidation starts on axes") {
				saw_deferred_reason = true
			}
		}
		delete(events)

		if ambient.tracking.total_allocation_count != ambient_allocations ||
		   ambient.tracking.current_memory_allocated != ambient_live {
			failed_cycle = cycle
			failed_allocations = ambient.tracking.total_allocation_count-ambient_allocations
			failed_live = ambient.tracking.current_memory_allocated
			break
		}
		for index in 0..<len(sentinel) {
			if sentinel[index] != u8(index*5+1) {
				failed_cycle = cycle
				break
			}
		}
		if failed_cycle >= 0 { break }
	}

	testing.expectf(t, failed_cycle < 0,
		"cycle %d formatted trace text on the thread temporary allocator (%d allocations, live %d bytes instead of %d)",
		failed_cycle, failed_allocations, failed_live, ambient_live)
	testing.expect(t, ambient.tracking.total_allocation_count == ambient_allocations,
		"description cycles must not allocate on context.temp_allocator")
	testing.expect(t, ambient.tracking.current_memory_allocated == ambient_live,
		"description cycles must leave the thread temporary arena at its baseline")
	testing.expect(t, rt.allocation_stats.scratch_alloc_calls > scratch_calls_before,
		"trace formatting should allocate through the runtime-owned scratch allocator")
	testing.expect(t, saw_measure_reason && saw_layout_reason && saw_deferred_reason,
		"the regression fixture should exercise formatted measure, layout, and deferred invalidation trace reasons")
}
