#+build !js

package web_host

import "core:encoding/json"
import "core:strings"
import "core:testing"
import alicorn "alicorn:runtime"

@(test)
test_browser_accessibility_payload_preserves_semantics_and_stable_ids :: proc(t: ^testing.T) {
	button_id := alicorn.Semantic_ID{namespace=0x42524F5753455201, value=1}
	field_id := alicorn.Semantic_ID{namespace=0x42524F5753455201, value=2}
	run_id := alicorn.Semantic_ID{namespace=0x42524F5753455202, value=1}
	snapshot := alicorn.Semantic_Snapshot{
		revision=19,
		keyboard_focus=field_id,
		nodes=make([dynamic]alicorn.Semantic_Node, 0, 3),
	}
	defer delete(snapshot.nodes)
	button_actions := alicorn.semantic_actions_add({}, .Press)
	button_actions = alicorn.semantic_actions_add(button_actions, .Focus)
	button_states := alicorn.semantic_states_add({}, .Disabled)
	append(&snapshot.nodes, alicorn.Semantic_Node{
		id=button_id,
		role=.Button,
		label="Search \"current\"",
		description="Run the current query",
		states=button_states,
		actions=button_actions,
		bounds=alicorn.Rect{x=25, y=15, w=50, h=20},
		has_bounds=true,
		tree_order=1,
	})
	field_actions := alicorn.semantic_actions_add({}, .Focus)
	field_actions = alicorn.semantic_actions_add(field_actions, .Set_Value)
	field_actions = alicorn.semantic_actions_add(field_actions, .Set_Text_Selection)
	append(&snapshot.nodes, alicorn.Semantic_Node{
		id=field_id,
		role=.Text_Field,
		label="Query",
		value="café",
		actions=field_actions,
		is_collection=false,
		tree_order=2,
	})
	append(&snapshot.nodes, alicorn.Semantic_Node{
		id=run_id,
		role=.Text_Run,
		parent=field_id,
		value="café",
		text_run_character_lengths=[]u8{1, 1, 2, 1},
		tree_order=3,
	})

	payload, status := browser_accessibility_payload_build(
		snapshot,
		"a11y-root",
		show_focus=true,
		viewport_width=400,
		viewport_height=300,
		allocator=context.temp_allocator,
	)
	defer delete(payload.nodes)
	if !testing.expect(t, status == .Success && payload.revision == 19 && len(payload.nodes) == 2,
	                   "the browser projection is bounded to exposed semantic controls") { return }
	button_view := payload.nodes[0]
	field_view := payload.nodes[1]
	testing.expect(t,
		button_view.id == browser_accessibility_semantic_dom_id("a11y-root", button_id) &&
		button_view.role == "button" && button_view.disabled && button_view.can_press &&
		button_view.has_bounds && button_view.bounds_x == 25 && button_view.bounds_y == 15 &&
		button_view.bounds_width == 50 && button_view.bounds_height == 20 &&
		field_view.role == "textbox" && !field_view.multiline && field_view.can_set_text_selection,
		"role, disabled state, edit actions, and stable namespaced IDs should survive projection")
	testing.expect(t, payload.focus == field_view.id && payload.show_focus &&
		payload.viewport_width == 400 && payload.viewport_height == 300,
		"keyboard focus, modality, and viewport geometry should map to the DOM projection")
	encoded, json_status := browser_accessibility_payload_json(payload, context.temp_allocator)
	defer delete(encoded, context.temp_allocator)
	json_text := string(encoded)
	testing.expect(t, json_status == .Success &&
		strings.contains(json_text, `"canSetTextSelection":true`) &&
		strings.contains(json_text, `"label":"Search \"current\""`) &&
		strings.contains(json_text, `"value":"café"`),
		"JSON output must safely preserve user text and action/state fields")
}

@(test)
test_browser_accessibility_payload_publishes_context_menu_collection :: proc(t: ^testing.T) {
	menu_id := alicorn.Semantic_ID{namespace=0x544553544D454E55, value=1}
	first_id := alicorn.Semantic_ID{namespace=0x544553544D454E55, value=2}
	second_id := alicorn.Semantic_ID{namespace=0x544553544D454E55, value=3}
	dismiss := alicorn.semantic_actions_add({}, .Dismiss)
	snapshot := alicorn.Semantic_Snapshot{
		revision=24,
		nodes=make([dynamic]alicorn.Semantic_Node, 0, 3),
	}
	defer delete(snapshot.nodes)
	append(&snapshot.nodes, alicorn.Semantic_Node{
		id=menu_id, role=.Menu, label="Text editing", is_collection=true,
		logical_count=2, realized_last=2, actions=dismiss, tree_order=1,
	})
	append(&snapshot.nodes, alicorn.Semantic_Node{
		id=first_id, role=.Menu_Item, label="Copy", parent=menu_id, collection_id=menu_id,
		position_in_set=0, size_of_set=2, actions=alicorn.semantic_actions_add({}, .Press), tree_order=2,
	})
	append(&snapshot.nodes, alicorn.Semantic_Node{
		id=second_id, role=.Menu_Item, label="Paste", parent=menu_id, collection_id=menu_id,
		states=alicorn.semantic_states_add({}, .Disabled), position_in_set=1, size_of_set=2, tree_order=3,
	})
	payload, status := browser_accessibility_payload_build(snapshot, "a11y-root", allocator=context.temp_allocator)
	defer delete(payload.nodes)
	if !testing.expect(t, status == .Success && len(payload.nodes) == 3, "the transient menu should reach the browser payload") { return }
	menu_view := payload.nodes[0]
	copy_view := payload.nodes[1]
	paste_view := payload.nodes[2]
	menu_dom_id := browser_accessibility_semantic_dom_id("a11y-root", menu_id)
	testing.expect(t, menu_view.role == "menu" && menu_view.collection && menu_view.can_dismiss &&
		copy_view.role == "menuitem" && paste_view.role == "menuitem" &&
		copy_view.parent == menu_dom_id && paste_view.parent == menu_dom_id &&
		copy_view.position_in_set == "1" && paste_view.position_in_set == "2" &&
		copy_view.size_of_set == "2" && paste_view.size_of_set == "2" &&
		paste_view.disabled && !paste_view.can_press,
		"browser publication preserves menu roles, parentage, one-based ARIA positions, and disabled state")
	encoded, json_status := browser_accessibility_payload_json(payload, context.temp_allocator)
	defer delete(encoded, context.temp_allocator)
	json_text := string(encoded)
	testing.expect(t, json_status == .Success && strings.contains(json_text, `"role":"menu"`) &&
		strings.contains(json_text, `"role":"menuitem"`) &&
		strings.contains(json_text, `"positionInSet":"1"`),
		"serialized browser accessibility data retains the menu collection contract")
}

@(test)
test_browser_accessibility_projection_rejects_invalid_and_oversized_roots :: proc(t: ^testing.T) {
	invalid, invalid_status := browser_accessibility_payload_build({}, "unsafe root")
	_ = invalid
	testing.expect(t, invalid_status == .Invalid_Root_ID,
		"DOM IDs must be safe before embedding them into browser integration calls")

	snapshot := alicorn.Semantic_Snapshot{
		nodes=make([dynamic]alicorn.Semantic_Node, BROWSER_ACCESSIBILITY_MAX_NODES+1),
	}
	defer delete(snapshot.nodes)
	for i in 0..<len(snapshot.nodes) {
		snapshot.nodes[i] = alicorn.Semantic_Node{
			id=alicorn.Semantic_ID{namespace=0x42524F5753455201, value=u64(i+1)},
			role=.Static_Text,
		}
	}
	too_many, status := browser_accessibility_payload_build(
		snapshot,
		"a11y-root",
		allocator=context.temp_allocator,
	)
	_ = too_many
	testing.expect(t, status == .Too_Many_Nodes,
		"a semantic tree above the DOM bound must fail closed rather than materialize unbounded controls")
}

@(test)
test_browser_accessibility_projection_caps_text_payload :: proc(t: ^testing.T) {
	large_value := strings.repeat("x", BROWSER_ACCESSIBILITY_MAX_TEXT_BYTES+1)
	defer delete(large_value)
	snapshot := alicorn.Semantic_Snapshot{
		nodes=make([dynamic]alicorn.Semantic_Node, 1),
	}
	defer delete(snapshot.nodes)
	snapshot.nodes[0] = alicorn.Semantic_Node{
		id=alicorn.Semantic_ID{namespace=0x42524F5753455201, value=1},
		role=.Static_Text,
		value=string(large_value),
	}
	payload, status := browser_accessibility_payload_build(
		snapshot,
		"a11y-root",
		allocator=context.temp_allocator,
	)
	_ = payload
	testing.expect(t, status == .Too_Much_Text,
		"a semantic snapshot with oversized text must fail closed before JSON serialization")
}

@(test)
test_browser_accessibility_replacement_diff_keeps_utf8_boundaries :: proc(t: ^testing.T) {
	testing.expect(t, browser_accessibility_text_difference("read cat", "read dog") == "dog",
		"replacement text should isolate the changed portion")
	testing.expect(t, browser_accessibility_text_difference("draft", "draft now") == " now",
		"insertions at the end should retain their leading space")
	testing.expect(t, browser_accessibility_text_difference("café", "cafe") == "e",
		"common multibyte characters should remain outside the replacement")
	testing.expect(t, browser_accessibility_text_difference("x🌍a", "x🙂a") == "🙂",
		"supplementary Unicode characters must remain whole UTF-8 units")
	testing.expect(t, browser_accessibility_text_difference("remove 🌍", "remove ") == "",
		"deletions should produce an empty inserted value")
}

@(test)
test_browser_accessibility_selection_maps_utf16_to_grapheme_boundaries :: proc(t: ^testing.T) {
	run := alicorn.Semantic_Node{
		role=.Text_Run,
		value="Aé🌍",
		text_run_character_lengths=[]u8{1, 2, 4},
	}
	middle, middle_ok := browser_accessibility_run_unit_index(run, 2, round_up=false)
	inside_astral_down, down_ok := browser_accessibility_run_unit_index(run, 3, round_up=false)
	inside_astral_up, up_ok := browser_accessibility_run_unit_index(run, 3, round_up=true)
	end, end_ok := browser_accessibility_run_unit_index(run, 4, round_up=false)
	testing.expect(t, browser_accessibility_run_utf16_length(run) == 4 &&
		middle_ok && middle == 2 && down_ok && inside_astral_down == 2 &&
		up_ok && inside_astral_up == 3 && end_ok && end == 3,
		"UTF-16 offsets should map to selectable grapheme boundaries and never split an astral scalar")
	malformed := alicorn.Semantic_Node{role=.Text_Run, value="é", text_run_character_lengths=[]u8{1}}
	_, malformed_ok := browser_accessibility_run_unit_index(malformed, 1, round_up=false)
	testing.expect(t, browser_accessibility_run_utf16_length(malformed) == -1 && !malformed_ok,
		"inconsistent run byte lengths must be rejected")
}

@(test)
test_browser_accessibility_role_mapping_covers_runtime_roles :: proc(t: ^testing.T) {
	testing.expect(t,
		browser_accessibility_role_name(.Button) == "button" &&
		browser_accessibility_role_name(.Text_Area) == "textbox" &&
		browser_accessibility_role_name(.Tree_Item) == "treeitem" &&
		browser_accessibility_role_name(.List_Box_Option) == "option" &&
		browser_accessibility_role_name(.Alert) == "alert" &&
		browser_accessibility_role_name(.Menu) == "menu" &&
		browser_accessibility_role_name(.Menu_Item) == "menuitem" &&
		browser_accessibility_role_name(.Grid) == "grid" &&
		browser_accessibility_role_name(.Grid_Cell) == "gridcell",
		"runtime semantic roles should map to browser ARIA roles")
}

@(test)
test_browser_accessibility_payload_json_is_strict_json :: proc(t: ^testing.T) {
	payload := Browser_Accessibility_Payload{root="a11y", revision=3}
	data, status := browser_accessibility_payload_json(payload, context.temp_allocator)
	defer delete(data, context.temp_allocator)
	value, parse_error := json.parse(string(data))
	defer json.destroy_value(value)
	testing.expect(t, status == .Success && parse_error == nil,
		"serialized accessibility payload must parse as strict JSON")
}

@(test)
test_browser_focus_marker_is_omitted_for_a_content_focus_field :: proc(t: ^testing.T) {
	field_id := alicorn.Semantic_ID{namespace=0x42524F5753455201, value=7}
	snapshot := alicorn.Semantic_Snapshot{revision=3, keyboard_focus=field_id, nodes=make([dynamic]alicorn.Semantic_Node, 0, 1)}
	defer delete(snapshot.nodes)
	append(&snapshot.nodes, alicorn.Semantic_Node{
		id=field_id, role=.Text_Field, label="Search",
		bounds=alicorn.Rect{x=10, y=10, w=100, h=24}, has_bounds=true,
	})
	payload, status := browser_accessibility_payload_build(snapshot, "alicorn-a11y", show_focus=true, viewport_width=300, viewport_height=200)
	defer delete(payload.nodes)
	testing.expect(t, status == .Success && payload.show_focus && payload.focus != "",
		"keyboard focus on an ordinary field shows the host's focus marker")
	delete(payload.nodes)

	snapshot.keyboard_focus_indicator_hidden = true
	payload, status = browser_accessibility_payload_build(snapshot, "alicorn-a11y", show_focus=true, viewport_width=300, viewport_height=200)
	testing.expect(t, status == .Success && !payload.show_focus && payload.focus != "",
		"a content-focus field keeps its semantic focus but asks the host to draw no marker")
}

// The third #308 trial: a list that only owns its options offered Focus, took a
// Tab stop, and bounced focus back to the previous control forever.
@(test)
test_browser_tab_stops_are_only_what_the_runtime_can_focus :: proc(t: ^testing.T) {
	list_id := alicorn.Semantic_ID{namespace=0x42524F5753455401, value=1}
	chosen_id := alicorn.Semantic_ID{namespace=0x42524F5753455401, value=2}
	other_id := alicorn.Semantic_ID{namespace=0x42524F5753455401, value=3}
	rt := alicorn.new_runtime(alicorn.Rect{0, 0, 400, 200})
	defer alicorn.destroy_runtime(&rt)
	ui, ok := alicorn.begin_frame(&rt)
	if !testing.expect(t, ok) { return }
	row := alicorn.container_begin(&ui, .Root, key="root", style=alicorn.layout_style(.Row))
	focus_action := alicorn.semantic_actions_add({}, .Focus)
	collection := alicorn.semantic_collection_begin(&ui, row, list_id, .List_Box, "Cone", 2,
		selected_id=chosen_id, realized_last=2, actions=focus_action)
	for id, index in ([2]alicorn.Semantic_ID{chosen_id, other_id}) {
		_, _ = alicorn.button_begin(&ui, "Option", key=alicorn.key_u64(u64(index)+1), focusable=index == 0)
		_ = alicorn.semantic_collection_item(&ui, collection, u64(index), {
			id=id, role=.List_Box_Option, label="Option", actions=alicorn.semantic_actions_add(focus_action, .Select),
		})
		alicorn.button_end(&ui)
	}
	alicorn.container_end(&ui)
	alicorn.end_frame(&ui)

	snapshot := alicorn.semantic_snapshot(&rt)
	defer alicorn.semantic_snapshot_destroy(&snapshot)
	payload, status := browser_accessibility_payload_build(snapshot, "a11y-root", rt=&rt)
	defer delete(payload.nodes)
	if !testing.expect_value(t, status, Browser_Accessibility_Projection_Status.Success) { return }
	stops := 0
	for node in payload.nodes {
		if node.tab_stop { stops += 1 }
		if node.role == "listbox" { testing.expect(t, node.can_focus && !node.tab_stop, "the list is not a Tab stop") }
	}
	testing.expect_value(t, stops, 1)
}

@(test)
test_browser_text_edit_is_one_scalar_safe_replacement :: proc(t: ^testing.T) {
	start, end, replacement := browser_accessibility_text_edit("a🐉b", "a🦊b")
	testing.expect_value(t, start, 1)
	testing.expect_value(t, end, 5)
	testing.expect_value(t, replacement, "🦊")
	start, end, replacement = browser_accessibility_text_edit("one two", "one")
	testing.expect_value(t, start, 3)
	testing.expect_value(t, end, 7)
	testing.expect_value(t, replacement, "")
}

@(test)
test_browser_caret_offsets_count_utf16_units :: proc(t: ^testing.T) {
	owner := alicorn.Semantic_ID{namespace=0x42524F5753455402, value=1}
	run := alicorn.Semantic_ID{namespace=0x42524F5753455402, value=2}
	snapshot := alicorn.Semantic_Snapshot{nodes=make([dynamic]alicorn.Semantic_Node, 0, 1)}
	defer delete(snapshot.nodes)
	append(&snapshot.nodes, alicorn.Semantic_Node{
		id=run, role=.Text_Run, parent=owner, value="é🐉x", text_run_character_lengths=[]u8{2, 4, 1}, tree_order=1,
	})
	for expected, index in ([4]int{0, 1, 3, 4}) {
		offset, ok := browser_accessibility_text_offset_utf16(snapshot, owner, {run_id=run, character_index=u64(index)})
		testing.expect(t, ok)
		testing.expect_value(t, offset, expected)
	}
	_, ok := browser_accessibility_text_offset_utf16(snapshot, owner, {run_id=run, character_index=4})
	testing.expect(t, !ok, "a position past the run is rejected")
}

@(test)
test_browser_input_types_map_to_runtime_editing :: proc(t: ^testing.T) {
	testing.expect_value(t, web_input_edit("insertText").kind, Web_Input_Edit_Kind.Insert)
	testing.expect_value(t, web_input_edit("insertFromPaste").kind, Web_Input_Edit_Kind.Paste)
	testing.expect_value(t, web_input_edit("historyUndo").key, alicorn.Application_Text_Navigation_Key.Undo)
	testing.expect_value(t, web_input_edit("insertReplacementText").kind, Web_Input_Edit_Kind.Native)
	testing.expect_value(t, web_input_edit("insertCompositionText").kind, Web_Input_Edit_Kind.Native)
}

@(test)
test_browser_text_field_names_the_row_it_points_at :: proc(t: ^testing.T) {
	field_id := alicorn.Semantic_ID{namespace=0x42524F5753455402, value=1}
	row_id := alicorn.Semantic_ID{namespace=0x42524F5753455402, value=2}
	snapshot := alicorn.Semantic_Snapshot{revision=1, keyboard_focus=field_id}
	append(&snapshot.nodes,
		alicorn.Semantic_Node{id=field_id, role=.Text_Field, label="Search", current_id=row_id},
		alicorn.Semantic_Node{id=row_id, role=.Button, label="First"})
	defer delete(snapshot.nodes)
	payload, status := browser_accessibility_payload_build(snapshot, "a11y-root")
	defer delete(payload.nodes)
	if !testing.expect_value(t, status, Browser_Accessibility_Projection_Status.Success) { return }
	testing.expect_value(t, payload.focus, payload.nodes[0].id)
	testing.expect_value(t, payload.nodes[0].current_id, payload.nodes[1].id)
}
