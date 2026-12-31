#+build !js
package alicorn

import "core:testing"

// Issue #352: a selected control that leaves the UI must leave the semantic
// tree too. Logical offscreen selection is retained only when the application
// explicitly describes the item as a logical collection member (virtual item)
// or the collection still names it as selected/current. A realized row that
// merely carried .Selected and is filtered out is removed, not converted into
// a detached Selected ghost.

STALE_SELECTION_TEST_NAMESPACE :: u64(0x5354414C4553454C)

stale_selection_test_id :: proc(value: u64) -> Semantic_ID {
	return Semantic_ID{namespace=STALE_SELECTION_TEST_NAMESPACE, value=value}
}

stale_selection_test_find :: proc(snapshot: Semantic_Snapshot, id: Semantic_ID) -> (node: Semantic_Node, found: bool) {
	for candidate in snapshot.nodes {
		if candidate.id == id { return candidate, true }
	}
	return {}, false
}

Stale_Selection_Control_Fixture :: struct {
	show_selected: bool,
	show_survivor: bool,
	selected_key:  string,
	// When true the reused key describes a fresh, unselected control.
	fresh_unselected: bool,
}

stale_selection_render_controls :: proc(
	rt: ^Runtime,
	fixture: Stale_Selection_Control_Fixture,
) -> (selected, survivor: Node_ID) {
	invalidate_root(rt, "stale selection control fixture")
	ui, ready := begin_frame(rt)
	if !ready { return }
	container_begin_simple(
		&ui,
		.Root,
		label="stale-selection-control-root",
		key=key_string("stale-selection-control-root"),
		style=layout_style(.Row, width=320, height=100, gap=8),
	)
	if fixture.show_selected {
		key := fixture.selected_key if len(fixture.selected_key) > 0 else "stale-selection-attack"
		_ = button(
			&ui,
			"Attack",
			key=key_string(key),
			style=layout_style(width=100, height=32),
			state=Button_State{selected=!fixture.fresh_unselected},
		)
		states: Semantic_States
		if !fixture.fresh_unselected { states = semantic_states_add(states, .Selected) }
		_ = semantic_description(
			&ui,
			.Radio_Button,
			"Attack",
			states=states,
			actions=semantic_actions_add({}, .Press),
		)
		selected = ui.runtime.pending[len(ui.runtime.pending)-1].description.id
	}
	if fixture.show_survivor {
		_ = button(
			&ui,
			"Sustain",
			key=key_string("stale-selection-sustain"),
			style=layout_style(width=100, height=32),
		)
		survivor = ui.runtime.pending[len(ui.runtime.pending)-1].description.id
	}
	container_end(&ui)
	end_frame(&ui)
	return
}

@(test)
test_removed_selected_control_leaves_semantic_snapshot_and_focus :: proc(t: ^testing.T) {
	rt := new_runtime(Rect{0, 0, 320, 100})
	defer destroy_runtime(&rt)

	selected, survivor := stale_selection_render_controls(&rt, {
		show_selected=true,
		show_survivor=true,
	})
	if !testing.expect(t, selected != 0 && survivor != 0, "fixture should emit both controls") { return }
	selected_id := semantic_visual_id(selected)
	survivor_id := semantic_visual_id(survivor)
	before := semantic_snapshot(&rt, context.temp_allocator)
	selected_node, selected_found := stale_selection_test_find(before, selected_id)
	testing.expect(t, selected_found && semantic_states_has(selected_node.states, .Selected),
		"the selected control should be exported before removal")
	semantic_snapshot_destroy(&before)

	testing.expect(t, focus(&rt, selected), "the selected control should take keyboard focus")
	base_revision := semantic_revision(&rt)

	_, _ = stale_selection_render_controls(&rt, {show_survivor=true})
	snapshot := semantic_snapshot(&rt, context.temp_allocator)
	defer semantic_snapshot_destroy(&snapshot)
	_, still_exported := stale_selection_test_find(snapshot, selected_id)
	testing.expect(t, !still_exported,
		"a removed selected control must disappear from the exported semantic snapshot")
	_, still_lookup := semantic_node_lookup(&rt, selected_id)
	testing.expect(t, !still_lookup,
		"a removed selected control must not remain as a detached semantic entity")
	testing.expect(t, snapshot.keyboard_focus != selected_id,
		"a removed focused control must not remain a keyboard-focus reference")
	testing.expect(t, snapshot.keyboard_focus == survivor_id,
		"keyboard focus should move to the surviving control")
	testing.expect(t, !semantic_action_request(&rt, selected_id, .Press),
		"a removed control must reject stale actions")
	event, queued := semantic_request_pop(&rt)
	testing.expect(t, !queued, "a stale action must not queue an application request")
	semantic_request_event_destroy(&rt, &event)
	delta := semantic_update_since(&rt, base_revision)
	testing.expect(t, !delta.requires_snapshot && semantic_virtual_test_has_id(delta.removed_ids, selected_id),
		"the semantic delta should report the removed selected control")
}

stale_selection_row_id :: proc(label: string) -> Semantic_ID {
	switch label {
	case "alpha": return stale_selection_test_id(101)
	case "beta": return stale_selection_test_id(102)
	case "gamma": return stale_selection_test_id(103)
	}
	return {}
}

Stale_Selection_Collection_Fixture :: struct {
	rows:        []string,
	selected:    string, // selected row label, or empty
	selected_id: string, // collection selected_id row label, or empty
}

stale_selection_render_collection :: proc(
	rt: ^Runtime,
	fixture: Stale_Selection_Collection_Fixture,
) -> (rows: [3]Node_ID, collection_node: Node_ID) {
	invalidate_root(rt, "stale selection collection fixture")
	ui, ready := begin_frame(rt)
	if !ready { return }
	container_begin_simple(
		&ui,
		.Root,
		label="stale-selection-collection-root",
		key=key_string("stale-selection-collection-root"),
		style=layout_style(.Column, width=320, height=180),
	)
	container_begin_simple(
		&ui,
		.Container,
		label="stale-selection-collection",
		key=key_string("stale-selection-collection"),
		style=layout_style(.Column, width=320, height=160),
	)
	collection_node = ui.runtime.pending[len(ui.runtime.pending)-1].description.id
	collection_semantic_id := stale_selection_test_id(1)
	selected_id := Semantic_ID{}
	if len(fixture.selected_id) > 0 {
		selected_id = stale_selection_row_id(fixture.selected_id)
	}
	collection := semantic_collection_begin(
		&ui,
		collection_node,
		collection_semantic_id,
		.List_Box,
		"Audio results",
		u64(len(fixture.rows)),
		selected_id=selected_id,
		realized_first=0,
		realized_last=u64(len(fixture.rows)),
	)
	for label, index in fixture.rows {
		selected := label == fixture.selected
		_ = button(
			&ui,
			label,
			key=key_string(label),
			style=layout_style(width=300, height=24),
			state=Button_State{selected=selected},
		)
		rows[index] = ui.runtime.pending[len(ui.runtime.pending)-1].description.id
		states := Semantic_States{}
		if selected { states = semantic_states_add(states, .Selected) }
		_ = semantic_collection_item(&ui, collection, u64(index), Semantic_Node_Description{
			id=stale_selection_row_id(label),
			role=.List_Box_Option,
			label=label,
			states=states,
			actions=semantic_actions_add({}, .Press),
		})
	}
	container_end(&ui)
	container_end(&ui)
	end_frame(&ui)
	return
}

@(test)
test_filtered_selected_collection_row_is_removed_not_retained_selected :: proc(t: ^testing.T) {
	for explicit_selection in ([]bool{false, true}) {
		rt := new_runtime(Rect{0, 0, 320, 180})
		defer destroy_runtime(&rt)
		rows_before, _ := stale_selection_render_collection(&rt, {
			rows={"alpha", "beta", "gamma"},
			selected="alpha",
			selected_id="alpha" if explicit_selection else "",
		})
		selected_row := rows_before[0]
		removed_id := stale_selection_row_id("alpha")
		survivor_id := stale_selection_row_id("beta")
		if !testing.expect(t, selected_row != 0, "fixture should realize the selected row") { continue }
		before := semantic_snapshot(&rt, context.temp_allocator)
		removed_node, found := stale_selection_test_find(before, removed_id)
		testing.expect(t, found && semantic_states_has(removed_node.states, .Selected),
			"the selected collection row should be exported before filtering")
		semantic_snapshot_destroy(&before)
		testing.expect(t, focus(&rt, selected_row), "the selected row should take keyboard focus")
		base_revision := semantic_revision(&rt)

		// Filter out the selected first row. The application updates the list
		// metadata to the surviving rows (and selects a surviving row when the
		// collection had an explicit selection).
		rows_after, _ := stale_selection_render_collection(&rt, {
			rows={"beta", "gamma"},
			selected="beta" if explicit_selection else "",
			selected_id="beta" if explicit_selection else "",
		})
		snapshot := semantic_snapshot(&rt, context.temp_allocator)
		defer semantic_snapshot_destroy(&snapshot)
		_, still_exported := stale_selection_test_find(snapshot, removed_id)
		testing.expect(t, !still_exported,
			"a filtered-out selected row must disappear from the semantic snapshot")
		_, removed_lookup := semantic_node_lookup(&rt, removed_id)
		testing.expect(t, !removed_lookup,
			"a filtered-out selected row must not survive as a detached Selected entity")
		stale_selected := false
		for node in snapshot.nodes {
			if node.label == "alpha" && semantic_states_has(node.states, .Selected) { stale_selected = true }
		}
		testing.expect(t, !stale_selected, "no Selected control may remain for the filtered row")
		testing.expect(t, !semantic_action_request(&rt, removed_id, .Press),
			"a filtered-out row must reject stale actions")
		event, queued := semantic_request_pop(&rt)
		testing.expect(t, !queued, "a filtered row action must not queue a request")
		semantic_request_event_destroy(&rt, &event)
		testing.expect(t, snapshot.keyboard_focus != semantic_visual_id(selected_row),
			"the removed row must not remain a keyboard-focus reference")
		testing.expect(t, snapshot.keyboard_focus == survivor_id && rows_after[0] != 0,
			"keyboard focus should move to the surviving first row")
		delta := semantic_update_since(&rt, base_revision)
		testing.expect(t, !delta.requires_snapshot && semantic_virtual_test_has_id(delta.removed_ids, removed_id),
			"the semantic delta should report the filtered row as removed")
		if explicit_selection {
			collection, collection_found := semantic_node_lookup(&rt, stale_selection_test_id(1))
			testing.expect(t, collection_found && collection.selected_id == survivor_id,
				"the collection should name the surviving selected row, not the removed row")
		}
	}
}

@(test)
test_removed_selected_control_with_visible_exit_detaches_semantics :: proc(t: ^testing.T) {
	rt := presence_test_runtime(t)
	defer destroy_runtime(&rt)

	build :: proc(rt: ^Runtime, show_selected: bool) -> (selected, survivor: Node_ID) {
		invalidate_root(rt, "stale selection visible exit fixture")
		ui, ready := begin_frame(rt)
		if !ready { return }
		container_begin_simple(
			&ui,
			.Root,
			label="stale-exit-root",
			key=key_string("stale-exit-root"),
			style=layout_style(.Row, width=300, height=100, gap=8),
		)
		if show_selected {
			_ = button(
				&ui,
				"Ghost",
				key=key_string("stale-exit-selected"),
				style=layout_style(width=100, height=32),
				state=Button_State{selected=true},
			)
			selected = ui.runtime.pending[len(ui.runtime.pending)-1].description.id
			_ = semantic_description(
				&ui,
				.Radio_Button,
				"Ghost",
				states=semantic_states_add({}, .Selected),
				actions=semantic_actions_add({}, .Press),
			)
			_ = motion_presence_declare(rt, selected, offset={-20, 0})
		}
		_ = button(&ui, "Keep", key=key_string("stale-exit-survivor"), style=layout_style(width=100, height=32))
		survivor = ui.runtime.pending[len(ui.runtime.pending)-1].description.id
		container_end(&ui)
		end_frame(&ui)
		return
	}
	selected, _ := build(&rt, true)
	if !testing.expect(t, selected != 0, "fixture should build the selected control") { return }
	selected_id := semantic_visual_id(selected)
	// Let the entrance settle so the removal produces an exit rather than a cut.
	for step in 0..<120 {
		at := rt.motion_time+Motion_Time(16_000_000*(step+1))
		if presence_test_step(&rt, at).active_owners == 0 { break }
	}
	_, _ = build(&rt, false)
	stats := motion_exit_stats(&rt)
	testing.expect(t, stats.active > 0, "a declared control should leave through a visible exit")
	_, still_found := semantic_node_lookup(&rt, selected_id)
	testing.expect(t, !still_found,
		"semantics must detach at removal even while the exit picture lingers")
	snapshot := semantic_snapshot(&rt, context.temp_allocator)
	defer semantic_snapshot_destroy(&snapshot)
	_, exported := stale_selection_test_find(snapshot, selected_id)
	testing.expect(t, !exported, "the exit ghost must not remain in the semantic snapshot")
	testing.expect(t, !semantic_action_request(&rt, selected_id, .Press),
		"the exit ghost must reject stale actions")
	event, queued := semantic_request_pop(&rt)
	testing.expect(t, !queued, "no request should queue for the exit ghost")
	semantic_request_event_destroy(&rt, &event)
	presence_test_settle(t, &rt)
	testing.expect(t, !motion_exits_active(&rt), "the visual exit should finish normally")
}

@(test)
test_removing_entity_scrubs_collection_selection_and_focus_references :: proc(t: ^testing.T) {
	rt := new_runtime(Rect{0, 0, 320, 180})
	defer destroy_runtime(&rt)
	collection_id := stale_selection_test_id(0xE001)
	item_id := stale_selection_test_id(0xE002)
	_ = semantic_node_set(&rt, Semantic_Node_Description{
		id=collection_id,
		role=.List,
		label="Hits",
		is_collection=true,
		logical_count=10,
		selected_id=item_id,
	})
	_ = semantic_node_set(&rt, Semantic_Node_Description{
		id=item_id,
		role=.List_Item,
		label="Removed hit",
		parent=collection_id,
		collection_id=collection_id,
		position_in_set=2,
		size_of_set=10,
		is_virtual_item=true,
		states=semantic_states_add({}, .Selected),
		actions=semantic_actions_add({}, .Press),
	})
	_ = semantic_commit(&rt)
	_ = semantic_focus_set(&rt, item_id, 0)
	base_revision := semantic_revision(&rt)

	testing.expect(t, semantic_node_remove(&rt, item_id), "the logical item should be removable")
	_ = semantic_commit(&rt)
	collection, found := semantic_node_lookup(&rt, collection_id)
	testing.expect(t, found && collection.selected_id == (Semantic_ID{}),
		"removing an item must clear the collection's selected reference to it")
	testing.expect(t, semantic_focus_state(&rt).id == (Semantic_ID{}),
		"removing a semantically focused entity must clear that focus reference")
	testing.expect(t, !semantic_action_request(&rt, item_id, .Press),
		"the removed logical item must reject stale actions")
	delta := semantic_update_since(&rt, base_revision)
	testing.expect(t, !delta.requires_snapshot &&
		semantic_virtual_test_has_id(delta.removed_ids, item_id) &&
		semantic_virtual_test_has_id(delta.changed_ids, collection_id),
		"the delta should remove the item and republish the collection without the dangling selection")
}

@(test)
test_removed_collection_with_selected_realized_row_leaves_no_ghost :: proc(t: ^testing.T) {
	rt := new_runtime(Rect{0, 0, 320, 180})
	defer destroy_runtime(&rt)
	rows, _ := stale_selection_render_collection(&rt, {
		rows={"alpha", "beta"},
		selected="alpha",
		selected_id="alpha",
	})
	_ = rows
	testing.expect(t, len(rt.semantic_entities) == 3, "fixture should export collection and two rows")

	invalidate_root(&rt, "remove the whole selected collection")
	ui, ready := begin_frame(&rt)
	if ready {
		container_begin_simple(
			&ui,
			.Root,
			label="stale-selection-collection-root",
			key=key_string("stale-selection-collection-root"),
			style=layout_style(.Column, width=320, height=180),
		)
		container_end(&ui)
		end_frame(&ui)
	}
	snapshot := semantic_snapshot(&rt, context.temp_allocator)
	defer semantic_snapshot_destroy(&snapshot)
	stale_found := false
	for node in snapshot.nodes {
		if node.id == stale_selection_row_id("alpha") || node.id == stale_selection_test_id(1) ||
			node.label == "alpha" || semantic_states_has(node.states, .Selected) {
			stale_found = true
		}
	}
	testing.expect(t, !stale_found,
		"closing a collection must not leave its collection or selected row as detached Selected semantics")
	testing.expect(t, !semantic_action_request(&rt, stale_selection_row_id("alpha"), .Press),
		"the removed selected row must reject stale actions")
}

@(test)
test_reused_key_selected_control_starts_fresh :: proc(t: ^testing.T) {
	rt := new_runtime(Rect{0, 0, 320, 100})
	defer destroy_runtime(&rt)

	selected, survivor := stale_selection_render_controls(&rt, {
		show_selected=true,
		show_survivor=true,
	})
	if !testing.expect(t, selected != 0 && survivor != 0, "fixture should emit both controls") { return }
	first_id := semantic_visual_id(selected)
	testing.expect(t, focus(&rt, selected), "the selected control should take keyboard focus")

	// Remove it, leaving the surviving control focused.
	_, _ = stale_selection_render_controls(&rt, {show_survivor=true})
	// Reuse the same key for a fresh control that is not selected.
	reused_node, _ := stale_selection_render_controls(&rt, {
		show_selected=true,
		show_survivor=true,
		selected_key="stale-selection-attack",
		fresh_unselected=true,
	})
	reused_id := semantic_visual_id(reused_node)
	if !testing.expect(t, reused_id == first_id, "the same key should reuse the same visual identity") { return }
	reused, found := semantic_node_lookup(&rt, reused_id)
	testing.expect(t, found, "the reused-key control should be exported")
	testing.expect(t, !semantic_states_has(reused.states, .Selected),
		"a freshly described reused-key control must not inherit the stale Selected state")
	testing.expect(t, rt.semantic_keyboard_focus != reused_id,
		"the reused-key control must not inherit the old keyboard focus reference")
	snapshot := semantic_snapshot(&rt, context.temp_allocator)
	defer semantic_snapshot_destroy(&snapshot)
	testing.expect(t, snapshot.keyboard_focus == semantic_visual_id(survivor),
		"focus should stay on the surviving control rather than jumping to the reused key")
}
