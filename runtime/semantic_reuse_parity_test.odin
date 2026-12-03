#+build !js

package alicorn

import "core:fmt"
import "core:slice"
import "core:testing"

// Issue #284: the reuse-path semantic fast path must be invisible. Every frame
// of a mutation sequence is described identically into two runtimes, one with
// the fast path and one forced through the reference semantic sync. After each
// frame the semantic snapshots, the incremental update streams and the
// keyboard focus must be identical, and the fast path must actually engage on
// unchanged frames. The sequence includes changes that leave the visual
// description identical but change semantics: descriptions, live politeness,
// an ancestor gaining or losing a role, sibling geometry and focus.

SEMANTIC_PARITY_NAMESPACE :: u64(0x284)

Semantic_Parity_State :: struct {
	group_role: bool,
	augment: string,
	live: Semantic_Live_Announcement,
	labels: [5]string,
	order: [5]int,
	present: [5]bool,
	disabled: bool,
	slider: f32,
	spacer_width: f32,
	selected: u64,
	buffer: Text_Field_Buffer,
}

semantic_parity_describe :: proc(rt: ^Runtime, state: ^Semantic_Parity_State) -> (buttons: [5]Node_ID, field: Node_ID) {
	invalidate_root(rt, "semantic reuse parity frame")
	ui, build := begin_frame(rt)
	if !build { return }
	container_begin(&ui, .Root, key=key_string("parity-root"), style=layout_style(.Column, width=-1, height=-1, gap=2))
	container_begin(&ui, .Container, key=key_string("parity-group"), style=layout_style(.Column, width=-1, height=-1, gap=2))
	if state.group_role { _ = semantic_description(&ui, .Group, "Controls") }
	container_begin(&ui, .Container, key=key_string("parity-row"), style=layout_style(.Row, width=-1, height=24, gap=2))
	container_begin(&ui, .Container, key=key_string("parity-spacer"), style=layout_style(width=state.spacer_width, height=20))
	container_end(&ui)
	for index in state.order {
		if !state.present[index] { continue }
		buttons[index], _ = button_begin(&ui, state.labels[index], key_u64(u64(0x2840+index)),
			style=layout_style(width=72, height=20), state=Button_State{disabled=state.disabled && index == 2})
		if index == 1 && state.augment != "" { _ = semantic_augment(&ui, description=state.augment) }
		if index == 3 { _ = semantic_live_region(&ui, state.live) }
		button_end(&ui)
	}
	container_end(&ui)
	_ = slider_f32(&ui, "Volume", state.slider, 0, 1, key=key_string("parity-slider"), style=layout_style(width=160, height=18))
	_ = text(&ui, "Static caption", key=key_string("parity-caption"), style=layout_style(width=160, height=18))
	_ = semantic_static_text(&ui)
	field = text_field_controlled(&ui, &state.buffer, key=key_string("parity-field"), style=layout_style(width=200, height=24)).node
	panel := container_begin_simple(&ui, .Container, label="parity-list", key=key_string("parity-list"),
		style=layout_style(.Column, width=200, height=80))
	if panel != 0 {
		list_id := Semantic_ID{namespace=SEMANTIC_PARITY_NAMESPACE, value=100}
		selected := Semantic_ID{namespace=SEMANTIC_PARITY_NAMESPACE, value=200+state.selected}
		collection := semantic_collection_begin(&ui, panel, list_id, .List_Box, "Choices", 3,
			selected_id=selected, realized_first=0, realized_last=3)
		for position in 0..<u64(3) {
			row := container_begin_simple(&ui, .Container, label="parity-option", key=key_u64(0x2850+position),
				style=layout_style(.Row, height=20))
			if row != 0 {
				states := Semantic_States{}
				if position == state.selected { states += {.Selected} }
				_ = semantic_collection_item(&ui, collection, position, Semantic_Node_Description{
					id=Semantic_ID{namespace=SEMANTIC_PARITY_NAMESPACE, value=200+position},
					role=.List_Box_Option, label=fmt.tprintf("Option %d", position), states=states,
				})
				container_end(&ui)
			}
		}
		container_end(&ui)
	}
	container_end(&ui)
	container_end(&ui)
	end_frame(&ui)
	return
}

semantic_parity_runtime :: proc(t: ^testing.T, state: ^Semantic_Parity_State, reference: bool) -> Runtime {
	rt := new_runtime(Rect{0, 0, 640, 480})
	rt.semantic_reuse_fast_path_disabled = reference
	testing.expect(t, text_engine_load_font(&rt.text_engine, PHASE2_GUARD_FONT), "parity fixture font should load")
	ok: bool
	state.buffer, ok = text_field_buffer_init("editable", rt.persistent_allocator)
	testing.expect(t, ok, "parity text buffer should allocate")
	return rt
}

semantic_parity_ids_sorted :: proc(ids: []Semantic_ID) -> []Semantic_ID {
	result := slice.clone(ids, context.temp_allocator)
	slice.sort_by(result, proc(a, b: Semantic_ID) -> bool {
		if a.namespace != b.namespace { return a.namespace < b.namespace }
		return a.value < b.value
	})
	return result
}

semantic_parity_compare :: proc(t: ^testing.T, fast, reference: ^Runtime, from_fast, from_reference: u64, frame: string) {
	fast_snapshot := semantic_snapshot(fast, context.temp_allocator)
	reference_snapshot := semantic_snapshot(reference, context.temp_allocator)
	same := len(fast_snapshot.nodes) == len(reference_snapshot.nodes) &&
		fast_snapshot.keyboard_focus == reference_snapshot.keyboard_focus &&
		fast_snapshot.revision == reference_snapshot.revision
	mismatch := -1
	for index in 0..<min(len(fast_snapshot.nodes), len(reference_snapshot.nodes)) {
		if !semantic_node_equal(fast_snapshot.nodes[index], reference_snapshot.nodes[index]) {
			same = false
			if mismatch < 0 { mismatch = index }
		}
	}
	if mismatch >= 0 {
		testing.expectf(t, false, "%s: semantic node %d differs:\n  fast      %v\n  reference %v",
			frame, mismatch, fast_snapshot.nodes[mismatch], reference_snapshot.nodes[mismatch])
	}
	testing.expectf(t, same, "%s: fast-path and reference semantic snapshots must be identical (nodes %d/%d, revision %d/%d, focus %v/%v)",
		frame, len(fast_snapshot.nodes), len(reference_snapshot.nodes), fast_snapshot.revision, reference_snapshot.revision,
		fast_snapshot.keyboard_focus, reference_snapshot.keyboard_focus)
	fast_update := semantic_update_since(fast, from_fast)
	reference_update := semantic_update_since(reference, from_reference)
	testing.expectf(t, fast_update.requires_snapshot == reference_update.requires_snapshot &&
		fast_update.from_revision == reference_update.from_revision && fast_update.to_revision == reference_update.to_revision &&
		slice.equal(semantic_parity_ids_sorted(fast_update.changed_ids), semantic_parity_ids_sorted(reference_update.changed_ids)) &&
		slice.equal(semantic_parity_ids_sorted(fast_update.removed_ids), semantic_parity_ids_sorted(reference_update.removed_ids)),
		"%s: incremental semantic updates must match (changed %d/%d, removed %d/%d)", frame,
		len(fast_update.changed_ids), len(reference_update.changed_ids), len(fast_update.removed_ids), len(reference_update.removed_ids))
}

@(test)
test_semantic_reuse_fast_path_matches_reference_sync :: proc(t: ^testing.T) {
	states: [2]Semantic_Parity_State
	runtimes: [2]Runtime
	for &state, index in states {
		state = Semantic_Parity_State{
			labels={"Play", "Stop", "Record", "Loop", "Mute"},
			order={0, 1, 2, 3, 4},
			present={true, true, true, true, true},
			slider=0.5,
			spacer_width=20,
			live=.Polite,
		}
		runtimes[index] = semantic_parity_runtime(t, &state, index == 1)
	}
	defer for &rt, index in runtimes {
		text_field_buffer_destroy(&states[index].buffer)
		destroy_runtime(&rt)
	}
	Step :: enum {
		Initial, Unchanged_1, Unchanged_2, Unchanged_3, Augment, Live_Assertive, Group_Gains_Role, Unchanged_4,
		Group_Loses_Role, Unchanged_5, Label, Slider, Disabled, Focus, Geometry, Unchanged_6, Collection_Selection,
		Text_Edit, Reorder, Remove, Unchanged_7, Restore, Resize, Unchanged_8, Unchanged_9,
	}
	skipped_on_unchanged: u64 = 0
	buttons: [2][5]Node_ID
	fields: [2]Node_ID
	for step in Step {
		from: [2]u64
		for &rt, index in runtimes {
			rt_ptr := &rt
			state := &states[index]
			from[index] = semantic_revision(rt_ptr)
			switch step {
			case .Initial, .Unchanged_1, .Unchanged_2, .Unchanged_3, .Unchanged_4, .Unchanged_5, .Unchanged_6,
			     .Unchanged_7, .Unchanged_8, .Unchanged_9:
			case .Augment: state.augment = "Stops playback"
			case .Live_Assertive: state.live = .Assertive
			case .Group_Gains_Role: state.group_role = true
			case .Group_Loses_Role: state.group_role = false
			case .Label: state.labels[0] = "Pause"
			case .Slider: state.slider = 0.75
			case .Disabled: state.disabled = true
			case .Focus: testing.expect(t, focus(rt_ptr, buttons[index][4]), "parity focus target should accept focus")
			case .Geometry: state.spacer_width = 64
			case .Collection_Selection: state.selected = 2
			case .Text_Edit:
				testing.expect(t, focus(rt_ptr, fields[index]) && set_text_caret(rt_ptr, fields[index], len(state.buffer.text)),
					"parity field should take a caret")
				change := process_text_edit(rt_ptr, fields[index], Text_Edit{.Insert, " text"})
				text_change_destroy(rt_ptr, &change)
			case .Reorder: state.order = {4, 3, 2, 1, 0}
			case .Remove: state.present[2] = false
			case .Restore: state.present[2] = true
			case .Resize: rt.viewport = Rect{0, 0, 520, 420}
			}
			skipped_before := rt.stats.semantic_reuse_sync_skipped
			buttons[index], fields[index] = semantic_parity_describe(rt_ptr, state)
			for _ in 0..<8 {
				ui, build := begin_frame(rt_ptr)
				if !build { break }
				end_frame(&ui)
			}
			if index == 0 && (step == .Unchanged_3 || step == .Unchanged_9) {
				skipped_on_unchanged += rt.stats.semantic_reuse_sync_skipped-skipped_before
			}
		}
		testing.expectf(t, runtimes[0].diagnostic == "" && runtimes[1].diagnostic == "", "%v: fixture diagnostics: %q / %q",
			step, runtimes[0].diagnostic, runtimes[1].diagnostic)
		semantic_parity_compare(t, &runtimes[0], &runtimes[1], from[0], from[1], fmt.tprintf("%v", step))
	}
	testing.expect(t, runtimes[1].stats.semantic_reuse_sync_skipped == 0, "the reference runtime must never skip")
	testing.expectf(t, skipped_on_unchanged > 0, "the fast path should engage on stable unchanged frames (skipped %d)", skipped_on_unchanged)
}
