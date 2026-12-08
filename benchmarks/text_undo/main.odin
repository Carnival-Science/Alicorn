package main

// Compares undo-history storage policies for issue #295: one history for the
// focused field against lazy per-field history under a shared budget. The
// focused-only policy is emulated by releasing a field's history on blur.
//
//   odin run benchmarks/text_undo -collection:alicorn=. -o:speed
//
// Memory is the tracking allocator's live bytes, history enabled minus the same
// workload with history off.

import "core:fmt"
import "core:mem"
import "core:time"
import alicorn "alicorn:runtime"

Policy :: enum { Off, Focused_Only, Per_Field }

Result :: struct {
	live_bytes: int,
	accounted: int,
	revisit_undo: int, // of the last `revisit` edited fields, how many undo
	ns_per_edit: f64,
}

describe :: proc(rt: ^alicorn.Runtime, ids: []alicorn.Node_ID) {
	ui, build := alicorn.begin_frame(rt)
	if !build { return }
	alicorn.container_begin(&ui, .Root, key=alicorn.key_string("root"))
	for index in 0..<len(ids) {
		ids[index] = alicorn.text_field(&ui, "", key=alicorn.key_u64(u64(index+1)),
			style=alicorn.layout_style(width=300, height=24))
	}
	alicorn.container_end(&ui)
	alicorn.end_frame(&ui)
}

run :: proc(policy: Policy, fields, edited, keys, revisit: int, chunk := "a") -> (result: Result) {
	tracking: mem.Tracking_Allocator
	mem.tracking_allocator_init(&tracking, context.allocator)
	defer mem.tracking_allocator_destroy(&tracking)
	rt := alicorn.new_runtime(alicorn.Rect{0, 0, 800, 600},
		alicorn.Runtime_Config{persistent_allocator=mem.tracking_allocator(&tracking)})
	defer alicorn.destroy_runtime(&rt)
	if policy == .Off { alicorn.text_history_set_budget(&rt, -1) }
	ids := make([]alicorn.Node_ID, fields)
	defer delete(ids)
	describe(&rt, ids)

	start := time.tick_now()
	previous: alicorn.Node_ID
	for index in 0..<edited {
		id := ids[index]
		_ = alicorn.focus(&rt, id)
		if policy == .Focused_Only && previous != 0 { alicorn.text_history_release(&rt, previous) }
		previous = id
		for key in 0..<keys {
			change := alicorn.process_text_input(&rt, id, " " if chunk == "a" && key%6 == 5 else chunk)
			alicorn.text_change_destroy(&rt, &change)
		}
	}
	if edited > 0 { result.ns_per_edit = f64(time.duration_nanoseconds(time.tick_since(start)))/f64(edited*keys) }
	result.live_bytes = int(tracking.current_memory_allocated)
	result.accounted = alicorn.text_history_bytes(&rt)

	for offset in 1..=revisit {
		id := ids[edited-offset]
		_ = alicorn.focus(&rt, id)
		if policy == .Focused_Only && previous != id { alicorn.text_history_release(&rt, previous) }
		previous = id
		change := alicorn.text_field_undo(&rt, id)
		if change.changed { result.revisit_undo += 1 }
		alicorn.text_change_destroy(&rt, &change)
	}
	return
}

scenario :: proc(name: string, fields, edited, keys, revisit: int, chunk := "a") {
	off := run(.Off, fields, edited, keys, revisit, chunk)
	fmt.printfln("%s (%d fields, %d edited, %d edits each)", name, fields, edited, keys)
	for policy in ([]Policy{.Focused_Only, .Per_Field}) {
		result := run(policy, fields, edited, keys, revisit, chunk)
		fmt.printfln("  %-12v live +%8d B  accounted %8d B  undo on revisit %d/%d  %.0f ns/edit (off %.0f)",
			policy, result.live_bytes-off.live_bytes, result.accounted,
			result.revisit_undo, revisit, result.ns_per_edit, off.ns_per_edit)
	}
}

main :: proc() {
	scenario("untouched", 500, 0, 0, 0)
	scenario("form", 20, 20, 40, 10)
	scenario("every field edited", 500, 500, 40, 20)
	scenario("large pastes", 20, 20, 60, 10, "abcdefghijklmnopqrstuvwxyzabcdefghijklmnopqrstuvwxyzabcdefghijklmnopqrstuvwxyz0123456789abcdefghijklmnopqrstuvwxyzabcdefghijklmnopqrstuvwxyzabcdefghijkl")
}
