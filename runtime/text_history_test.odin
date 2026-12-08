#+build !js
package alicorn

import "core:mem"
import "core:strings"
import "core:testing"

// Undo history over a long session, and edits the application answers in one
// description after several of them.

@(private="file")
HISTORY_FIELDS :: 200

// history_describe describes the first count fields, each with its value.
@(private="file")
history_describe :: proc(rt: ^Runtime, ids: []Node_ID, values: []string, count: int) {
	invalidate_root(rt, "history churn")
	ui, build := begin_frame(rt)
	if !build { return }
	container_begin(&ui, .Root, key=key_string("root"))
	for index in 0..<len(ids) {
		ids[index] = 0
		if index < count {
			ids[index] = text_field(&ui, values[index], key=key_u64(u64(index+1)), style=layout_style(width=300, height=24))
		}
	}
	container_end(&ui)
	end_frame(&ui)
}

@(private="file")
history_type :: proc(rt: ^Runtime, id: Node_ID, text: string, count := 1) {
	for _ in 0..<count {
		change := process_text_input(rt, id, text)
		text_change_destroy(rt, &change)
	}
}

@(private="file")
history_undo :: proc(rt: ^Runtime, id: Node_ID) {
	change := text_field_undo(rt, id)
	text_change_destroy(rt, &change)
}

// history_allocated sums what is still allocated from text_history.odin: lists,
// text, records and the map that finds them.
@(private="file")
history_allocated :: proc(tracking: ^mem.Tracking_Allocator) -> (total: int) {
	for _, entry in tracking.allocation_map {
		if strings.has_suffix(entry.location.file_path, "text_history.odin") { total += entry.size }
	}
	return
}

@(test)
test_text_history_allocations_stay_bounded_over_a_long_session :: proc(t: ^testing.T) {
	BUDGET :: 64 * 1024
	// The map from field to history is the only allocation outside the budget.
	LIMIT :: BUDGET + BUDGET/4
	tracking: mem.Tracking_Allocator
	mem.tracking_allocator_init(&tracking, context.allocator)
	defer mem.tracking_allocator_destroy(&tracking)
	rt := new_runtime(Rect{0, 0, 800, 600}, Runtime_Config{persistent_allocator=mem.tracking_allocator(&tracking)})
	defer destroy_runtime(&rt)
	text_history_set_budget(&rt, BUDGET)
	ids: [HISTORY_FIELDS]Node_ID
	values: [HISTORY_FIELDS]string
	paste := strings.repeat("paste ", 200, context.temp_allocator)
	peak := 0

	check :: proc(t: ^testing.T, rt: ^Runtime, tracking: ^mem.Tracking_Allocator, peak: ^int, round: int) {
		allocated := history_allocated(tracking)
		peak^ = max(peak^, allocated)
		testing.expectf(t, allocated <= LIMIT && text_history_bytes(rt) <= BUDGET,
			"round %d: %d B allocated, %d B counted, budget %d B", round, allocated, text_history_bytes(rt), BUDGET)
	}

	// adopt makes every described value what the field now holds.
	adopt :: proc(rt: ^Runtime, ids: []Node_ID, values: []string) {
		for id, index in ids {
			if id == 0 { continue }
			value, _ := text_field_value(rt, id)
			values[index] = strings.clone(value, context.temp_allocator)
		}
	}

	for round in 0..<6 {
		history_describe(&rt, ids[:], values[:], HISTORY_FIELDS)
		for id, index in ids {
			_ = focus(&rt, id)
			switch (index+round)%4 {
			case 0: // a long list, undone and then replaced by one new edit
				history_type(&rt, id, "ab", TEXT_HISTORY_MAX_ENTRIES+20)
				for _ in 0..<TEXT_HISTORY_MAX_ENTRIES { history_undo(&rt, id) }
				history_type(&rt, id, "cd")
			case 1: history_type(&rt, id, "x", 60) // one merged run
			case 2: history_type(&rt, id, paste, 4)
			case 3: history_type(&rt, id, "z")
			}
			check(t, &rt, &tracking, &peak, round)
		}
		// Replace every other value, drop a third of the fields, then bring them back.
		adopt(&rt, ids[:], values[:])
		for index in 0..<HISTORY_FIELDS {
			if index%2 == round%2 { values[index] = "replaced" }
		}
		history_describe(&rt, ids[:], values[:], HISTORY_FIELDS*2/3)
		check(t, &rt, &tracking, &peak, round)
		history_describe(&rt, ids[:], values[:], HISTORY_FIELDS)
		for id in ids {
			_ = focus(&rt, id)
			history_type(&rt, id, "q")
		}
		check(t, &rt, &tracking, &peak, round)
	}
	testing.expectf(t, peak > BUDGET/2, "the session should reach the budget, peaked at %d B", peak)

	// Replacing every value frees every history.
	for index in 0..<HISTORY_FIELDS { values[index] = "final" }
	history_describe(&rt, ids[:], values[:], HISTORY_FIELDS)
	testing.expect_value(t, text_history_bytes(&rt), 0)
	testing.expect_value(t, len(rt.text_history.fields), 0)
}

@(test)
test_text_history_answers_several_edits_in_one_description :: proc(t: ^testing.T) {
	rt := new_runtime(Rect{0, 0, 800, 600})
	defer destroy_runtime(&rt)
	ids: [1]Node_ID
	values := [1]string{""}
	history_describe(&rt, ids[:], values[:], 1)
	id := ids[0]
	_ = focus(&rt, id)
	for key in ([]string{"a", "b", "c"}) {
		history_type(&rt, id, key)
		value, _ := text_field_value(&rt, id)
		values[0] = strings.clone(value, context.temp_allocator)
		history_describe(&rt, ids[:], values[:], 1)
	}

	// Several keystrokes refused together leave the earlier ones undoable.
	history_type(&rt, id, "d")
	history_type(&rt, id, "e")
	history_describe(&rt, ids[:], values[:], 1) // still "abc"
	testing.expect(t, text_field_can_undo(&rt, id))
	history_undo(&rt, id)
	value, _ := text_field_value(&rt, id)
	testing.expect_value(t, value, "")
	values[0] = ""
	history_describe(&rt, ids[:], values[:], 1)

	// A value that is neither the new text nor the old one is a replacement.
	history_type(&rt, id, "x")
	history_type(&rt, id, "y")
	values[0] = "x"
	history_describe(&rt, ids[:], values[:], 1)
	testing.expect(t, !text_field_can_undo(&rt, id) && !text_field_can_redo(&rt, id))
	testing.expect_value(t, text_history_bytes(&rt), 0)
}

// A controlled field adopts edits while it is described, not in a change handler.
@(test)
test_text_history_works_with_a_controlled_buffer :: proc(t: ^testing.T) {
	rt := new_runtime(Rect{0, 0, 800, 600})
	defer destroy_runtime(&rt)
	buffer, ok := text_field_buffer_init("", context.allocator)
	if !testing.expect(t, ok) { return }
	defer text_field_buffer_destroy(&buffer)

	describe :: proc(rt: ^Runtime, buffer: ^Text_Field_Buffer) -> (id: Node_ID) {
		invalidate_root(rt, "controlled history")
		ui, build := begin_frame(rt)
		if !build { return }
		container_begin(&ui, .Root, key=key_string("root"))
		id = text_field_controlled(&ui, buffer, key=key_string("field"), style=layout_style(width=300, height=24)).node
		container_end(&ui)
		end_frame(&ui)
		return
	}

	id := describe(&rt, &buffer)
	_ = focus(&rt, id)
	history_type(&rt, id, "name")
	describe(&rt, &buffer)
	testing.expect_value(t, buffer.text, "name")
	testing.expect(t, text_field_can_undo(&rt, id))
	history_undo(&rt, id)
	describe(&rt, &buffer)
	testing.expect_value(t, buffer.text, "")
	testing.expect(t, text_field_can_redo(&rt, id))

	_ = text_field_buffer_set(&buffer, "loaded")
	describe(&rt, &buffer)
	_ = text_field_buffer_set(&buffer, "")
	describe(&rt, &buffer)
	testing.expect(t, !text_field_can_undo(&rt, id) && !text_field_can_redo(&rt, id))
}
