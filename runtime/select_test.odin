#+build !js
package alicorn

import "core:testing"
import "core:fmt"
import "core:mem"

SELECT_TEST_OPTIONS :: [4]Select_Option{
	{key=10, label="Alpha"},
	{key=20, label="Beta"},
	{key=30, label="Charlie"},
	{key=40, label="Unavailable", disabled=true},
}

select_test_build :: proc(rt: ^Runtime) -> (result: Select_Result, trigger: Node_ID) {
	if !rt.invalidated { invalidate_root(rt, "select test rebuild") }
	ui, build := begin_frame(rt)
	if !build { return }
	options := SELECT_TEST_OPTIONS
	container_begin_simple(&ui, .Root, label="select-test-root", key=key_string("root"), style=layout_style(.Column, width=300, height=240, gap=8, padding=10))
	result = select_control(
		&ui,
		key_string("appearance-theme"),
		"Theme",
		options[:],
		20,
	)
	trigger = rt.pending[len(rt.pending)-1].description.id
	container_end(&ui)
	end_frame(&ui)
	return
}

select_test_open :: proc(rt: ^Runtime) -> (trigger: Node_ID) {
	_, trigger = select_test_build(rt)
	if trigger == 0 { return }
	if node, ok := rt.nodes[trigger]; ok {
		x := node.bounds.x+node.bounds.w/2
		y := node.bounds.y+node.bounds.h/2
		_ = process_pointer(rt, Pointer_Event{kind=.Down, x=x, y=y, button=POINTER_BUTTON_PRIMARY})
		_ = process_pointer(rt, Pointer_Event{kind=.Up, x=x, y=y, button=POINTER_BUTTON_PRIMARY})
	}
	_, trigger = select_test_build(rt)
	return
}

select_test_row :: proc(rt: ^Runtime, label: string) -> Node_ID {
	for id in rt.order {
		if node, ok := rt.nodes[id]; ok && node.active && node.kind == .Button && node.label == label && node.parent != 0 {
			if parent, parent_ok := rt.nodes[node.parent]; parent_ok && parent.kind == .Virtual_List { return id }
		}
	}
	return 0
}

@(test)
test_select_opens_anchored_listbox_with_theme_semantics_and_selected_focus :: proc(t: ^testing.T) {
	rt := new_runtime(Rect{0, 0, 360, 240})
	defer destroy_runtime(&rt)
	_, trigger := select_test_build(&rt)
	if trigger == 0 { testing.expect(t, false, "Select trigger should be retained"); return }
	before := rt.nodes[trigger].bounds
	testing.expect(t, rt.nodes[trigger].label == "Beta" && rt.nodes[trigger].icon_id == .Chevron_Down,
		"the Select trigger should keep its value text separate from a font-independent chevron icon")
	trigger_icon_seen := false
	for command in rt.nodes[trigger].paint {
		if icon, ok := command.payload.(Icon_Paint); ok && icon.id == .Chevron_Down { trigger_icon_seen = true }
	}
	testing.expect(t, trigger_icon_seen, "the Select trigger should retain a separate vector chevron paint command")
	trigger_semantic, found := semantic_node_lookup(&rt, semantic_visual_id(trigger))
	testing.expect(t, found && trigger_semantic.role == .Combo_Box && trigger_semantic.label == "Theme" && trigger_semantic.value == "Beta",
		"closed trigger semantics should expose the field name and selected value")

	opened_trigger := select_test_open(&rt)
	testing.expect(t, opened_trigger == trigger && context_menu_is_open(&rt), "pointer activation should open the Select-owned popup")
	testing.expect(t, rt.nodes[trigger].bounds == before, "opening a Select overlay must not move the ordinary workbench geometry")
	testing.expect(t, select_wants_text_input(&rt), "the open listbox should request native text input for type-ahead")

	first := select_test_row(&rt, "Alpha")
	selected := select_test_row(&rt, "Beta")
	last := select_test_row(&rt, "Charlie")
	disabled := select_test_row(&rt, "Unavailable")
	testing.expect(t, first != 0 && selected != 0 && last != 0 && disabled != 0, "all bounded option rows should be present in the retained popup")
	if selected != 0 && disabled != 0 {
		selected_node := rt.nodes[selected]
		selected_rest := style_button_resolve_retained(&rt, selected_node, Button_Visual_State{selected=true})
		selected_hover := style_button_resolve_retained(&rt, selected_node, Button_Visual_State{selected=true, hovered=true})
		selected_base := style_button_resolve(&rt, selected_node.style_environment, .Quiet, Button_Visual_State{selected=true, hovered=true})
		selected_base.surface.a = 1
		expected_selected_hover := style_color_mix(
			selected_base.surface,
			style_environment_color(&rt, selected_node.style_environment, .Accent_Hover),
			0.26,
		)
		disabled_style := style_button_resolve_retained(&rt, rt.nodes[disabled], Button_Visual_State{hovered=true, disabled=true})
		disabled_base := style_button_resolve(
			&rt,
			rt.nodes[disabled].style_environment,
			.Quiet,
			Button_Visual_State{hovered=true, disabled=true},
		)
		testing.expect(t, selected_rest.surface.a > 0 && selected_hover.surface == expected_selected_hover,
			"Select options should keep persistent selection and share context-menu hover through the popup list")
		testing.expect(t, disabled_style == disabled_base,
			"disabled Select options should preserve their disabled recipe without an interactive hover fill")
	}
	testing.expect(t, rt.focused == selected, "opening should focus the selected enabled option")
	panel := rt.nodes[rt.context_menu.panel]
	testing.expect(t, panel.bounds.x >= rt.viewport.x && panel.bounds.y >= rt.viewport.y &&
		panel.bounds.x+panel.bounds.w <= rt.viewport.x+rt.viewport.w && panel.bounds.y+panel.bounds.h <= rt.viewport.y+rt.viewport.h,
		"the anchored panel should flip or clamp inside the viewport")

	listbox, listbox_found := semantic_node_lookup(&rt, rt.select.list_semantic_id)
	option, option_found := semantic_node_lookup(&rt, rt.select.option_semantic_ids[1])
	testing.expect(t, listbox_found && listbox.role == .List_Box && listbox.parent == semantic_visual_id(trigger) &&
		listbox.selected_id == rt.select.option_semantic_ids[1] && listbox.logical_count == 4,
		"the popup should publish a named List_Box related to the Combo_Box")
	testing.expect(t, option_found && option.role == .List_Box_Option && semantic_states_has(option.states, .Selected) &&
		semantic_actions_has(option.actions, .Select),
		"the controlled selected value should be a selectable, selected option")
}

@(test)
test_select_coexists_above_notices_and_outside_click_dismisses_only_select :: proc(t: ^testing.T) {
	rt := new_runtime(Rect{0, 0, 360, 240})
	defer destroy_runtime(&rt)
	if !text_engine_load_font(&rt.text_engine, NOTICE_TEST_FONT) {
		testing.expect(t, false, "overlay precedence fixture should load its UI font")
		return
	}
	retry := [1]Notice_Action{{id=Action_ID(991), label="Retry"}}
	notice := Notice{
		id="select-overlap-test",
		title="Folder needs refresh",
		message="The folder contents may be out of date.",
		severity=.Warning,
		lifetime=.Persistent,
		placement=.Toast,
		actions=retry[:],
	}
	testing.expect(t, notice_post(&rt, notice, 1), "the persistent actionable toast should post")
	trigger := select_test_open(&rt)
	if trigger == 0 { testing.expect(t, false, "the Select trigger should open"); return }
	notice_card := notice_test_find_node(&rt, "notice-card")
	panel := context_menu_test_find(&rt, "context-menu-panel", .Context_Menu_Panel)
	option := select_test_row(&rt, "Alpha")
	if notice_card == 0 || panel == 0 || option == 0 {
		testing.expect(t, false, "the toast and Select popup should both remain retained while Select is open")
		return
	}
	card_bounds, panel_bounds := rt.nodes[notice_card].bounds, rt.nodes[panel].bounds
	overlap := rect_intersection(card_bounds, panel_bounds)
	testing.expect(t, overlap.w > 0 && overlap.h > 0,
		"the fixture should exercise actual overlap between the toast and anchored popup")
	option_bounds := rt.nodes[option].bounds
	target := hit_test(&rt, option_bounds.x+option_bounds.w/2, option_bounds.y+option_bounds.h/2)
	testing.expect(t, target == option,
		"the Select listbox should own pointer input above overlapping notice content")

	close := notice_test_find_node(&rt, "", .Button)
	if close == 0 { testing.expect(t, false, "the notice should retain an accessible close button"); return }
	close_bounds := rt.nodes[close].bounds
	x, y := close_bounds.x+close_bounds.w/2, close_bounds.y+close_bounds.h/2
	if !rect_contains(panel_bounds, x, y) {
		outside_target := process_pointer(&rt, Pointer_Event{kind=.Down, x=x, y=y, button=POINTER_BUTTON_PRIMARY})
		testing.expect(t, outside_target == rt.context_menu.overlay && !context_menu_is_open(&rt),
			"pressing the notice behind the popup should first be consumed to dismiss Select")
		_, _ = select_test_build(&rt)
		_, notice_root := select_test_build(&rt)
		testing.expect(t, notice_root != 0 && rt.notice_count == 1,
			"dismissing Select should leave the actionable notice available to the user")
	}
}

@(test)
test_select_semantic_expand_before_first_open_and_collapse :: proc(t: ^testing.T) {
	rt := new_runtime(Rect{0, 0, 360, 240})
	defer destroy_runtime(&rt)
	_, trigger := select_test_build(&rt)
	if trigger == 0 { testing.expect(t, false, "Select trigger should be retained"); return }
	trigger_id := semantic_visual_id(trigger)
	testing.expect(t, semantic_action_request(&rt, trigger_id, .Expand),
		"AccessKit Expand should queue for a Select that has never been opened")
	_, _ = select_test_build(&rt)
	semantic, found := semantic_node_lookup(&rt, trigger_id)
	testing.expect(t, context_menu_is_open(&rt) && found && semantic_states_has(semantic.states, .Expanded),
		"the next application description should realize the pending semantic expansion")
	testing.expect(t, semantic_action_request(&rt, trigger_id, .Collapse),
		"AccessKit Collapse should close the active Select popup")
	_, _ = select_test_build(&rt)
	testing.expect(t, !context_menu_is_open(&rt), "semantic Collapse should dismiss the popup")
}

select_modal_expand_test_build :: proc(rt: ^Runtime) -> Node_ID {
	if !rt.invalidated { invalidate_root(rt, "Select modal semantic-action test rebuild") }
	ui, build := begin_frame(rt)
	if !build { return 0 }
	options := SELECT_TEST_OPTIONS
	container_begin_simple(&ui, .Root, label="select-modal-semantic-root", key=key_string("root"), style=layout_style(.Column, width=300, height=240, padding=10))
	_ = select_control(&ui, key_string("appearance-theme"), "Theme", options[:], 20)
	trigger := rt.select.trigger_node
	container_end(&ui)
	modal_overlay_begin(&ui, key_string("select-semantic-modal"), style=layout_style(.Column))
	button(&ui, "Modal owner", key=key_string("select-semantic-modal-owner"), style=layout_style(width=160, height=32))
	modal_overlay_end(&ui)
	end_frame(&ui)
	return trigger
}

@(test)
test_select_semantic_expand_is_rejected_while_trigger_is_behind_modal :: proc(t: ^testing.T) {
	rt := new_runtime(Rect{0, 0, 360, 240})
	defer destroy_runtime(&rt)
	trigger := select_modal_expand_test_build(&rt)
	if trigger == 0 { testing.expect(t, false, "the background Select trigger should be realized"); return }
	trigger_id := semantic_visual_id(trigger)
	semantic, found := semantic_node_lookup(&rt, trigger_id)
	testing.expect(t, found && semantic.role == .Combo_Box && semantic_actions_has(semantic.actions, .Expand),
		"the covered Select should publish its ordinary semantic Expand action")
	if !found { return }
	testing.expect(t, !node_is_in_modal_overlay(&rt, trigger, modal_overlay_root(&rt)),
		"the Select trigger should be outside the active modal overlay")

	select_before := rt.select
	wakes_before := rt.stats.accessibility_action_wakes
	invalidated_before := rt.invalidated
	requests_before := len(rt.semantic_requests)
	testing.expect(t, !semantic_action_request(&rt, trigger_id, .Expand),
		"semantic Expand must reject a Select covered by a modal overlay")
	testing.expect(t, !rt.select.open && !rt.context_menu.open && !rt.select.expand_pending &&
		rt.select.pending_expand_id == select_before.pending_expand_id &&
		rt.select.trigger_node == select_before.trigger_node && rt.select.selected_key == select_before.selected_key,
		"a rejected Expand must leave Select and popup state unchanged")
	testing.expect(t, len(rt.semantic_requests) == requests_before &&
		rt.stats.accessibility_action_wakes == wakes_before && rt.invalidated == invalidated_before,
		"a rejected Expand must not queue semantic work, wake the host, or schedule a rebuild")
}

@(test)
test_select_escape_and_outside_pointer_dismiss_restore_trigger_focus :: proc(t: ^testing.T) {
	rt := new_runtime(Rect{0, 0, 360, 240})
	defer destroy_runtime(&rt)
	trigger := select_test_open(&rt)
	if trigger == 0 { testing.expect(t, false, "Select trigger should be retained"); return }
	testing.expect(t, select_handle_key(&rt, .Cancel), "Escape should be consumed by the open Select")
	_, _ = select_test_build(&rt)
	testing.expect(t, !context_menu_is_open(&rt) && rt.focused == trigger,
		"Escape should close the popup and restore trigger focus")

	_ = select_test_open(&rt)
	_ = process_pointer(&rt, Pointer_Event{kind=.Down, x=350, y=20, button=POINTER_BUTTON_PRIMARY})
	_ = process_pointer(&rt, Pointer_Event{kind=.Up, x=350, y=20, button=POINTER_BUTTON_PRIMARY})
	_, _ = select_test_build(&rt)
	testing.expect(t, !context_menu_is_open(&rt), "an outside pointer press should dismiss the popup")
}

@(test)
test_select_tab_closes_popup_and_moves_around_retiring_options :: proc(t: ^testing.T) {
	rt := new_runtime(Rect{0, 0, 420, 260})
	defer destroy_runtime(&rt)
	build := proc(rt: ^Runtime) -> (before, trigger, after: Node_ID) {
		options := SELECT_TEST_OPTIONS
		if !rt.invalidated { invalidate_root(rt, "Select Tab test rebuild") }
		ui, ready := begin_frame(rt)
		if !ready { return }
		container_begin_simple(&ui, .Root, label="select-tab-root", key=key_string("root"), style=layout_style(.Column, width=360, height=220, gap=8, padding=10))
		_ = button(&ui, "Before", key=key_string("before"), style=layout_style(width=120, height=32))
		before = rt.pending[len(rt.pending)-1].description.id
		_ = select_control(&ui, key_string("choice"), "Choice", options[:], 20)
		trigger = rt.pending[len(rt.pending)-1].description.id
		_ = button(&ui, "After", key=key_string("after"), style=layout_style(width=120, height=32))
		after = rt.pending[len(rt.pending)-1].description.id
		container_end(&ui)
		end_frame(&ui)
		return
	}
	before, trigger, after := build(&rt)
	if trigger == 0 || after == 0 { testing.expect(t, false, "tab focus fixture controls should be retained"); return }
	trigger_node := rt.nodes[trigger]
	_ = process_pointer(&rt, Pointer_Event{kind=.Down, x=trigger_node.bounds.x+trigger_node.bounds.w/2, y=trigger_node.bounds.y+trigger_node.bounds.h/2, button=POINTER_BUTTON_PRIMARY})
	_ = process_pointer(&rt, Pointer_Event{kind=.Up, x=trigger_node.bounds.x+trigger_node.bounds.w/2, y=trigger_node.bounds.y+trigger_node.bounds.h/2, button=POINTER_BUTTON_PRIMARY})
	before, trigger, after = build(&rt)
	testing.expect(t, select_handle_tab(&rt) && !context_menu_is_open(&rt) && rt.focused == after,
		"Tab should close the popup and skip its still-retained option nodes")
	_, trigger, _ = build(&rt)
	trigger_node = rt.nodes[trigger]
	_ = process_pointer(&rt, Pointer_Event{kind=.Down, x=trigger_node.bounds.x+trigger_node.bounds.w/2, y=trigger_node.bounds.y+trigger_node.bounds.h/2, button=POINTER_BUTTON_PRIMARY})
	_ = process_pointer(&rt, Pointer_Event{kind=.Up, x=trigger_node.bounds.x+trigger_node.bounds.w/2, y=trigger_node.bounds.y+trigger_node.bounds.h/2, button=POINTER_BUTTON_PRIMARY})
	_, trigger, _ = build(&rt)
	testing.expect(t, select_handle_tab(&rt, reverse=true) && !context_menu_is_open(&rt) && rt.focused == before,
		"Shift+Tab should close the popup and move backward from its trigger")
}

@(test)
test_select_keeps_the_open_owner_when_multiple_controls_are_described :: proc(t: ^testing.T) {
	rt := new_runtime(Rect{0, 0, 420, 260})
	defer destroy_runtime(&rt)
	options := SELECT_TEST_OPTIONS
	build := proc(rt: ^Runtime, options: []Select_Option) -> (first, second: Node_ID) {
		if !rt.invalidated { invalidate_root(rt, "multiple Select test rebuild") }
		ui, ready := begin_frame(rt)
		if !ready { return }
		container_begin_simple(&ui, .Root, label="multiple-select-root", key=key_string("root"), style=layout_style(.Column, width=360, height=220, gap=8, padding=10))
		_ = select_control(&ui, key_string("first-choice"), "First", options[:], 20)
		first = rt.pending[len(rt.pending)-1].description.id
		_ = select_control(&ui, key_string("second-choice"), "Second", options[:], 10)
		second = rt.pending[len(rt.pending)-1].description.id
		container_end(&ui)
		end_frame(&ui)
		return
	}
	first, _ := build(&rt, options[:])
	if first == 0 { testing.expect(t, false, "both Select controls should be retained"); return }
	first_node := rt.nodes[first]
	x, y := first_node.bounds.x+first_node.bounds.w/2, first_node.bounds.y+first_node.bounds.h/2
	_ = process_pointer(&rt, Pointer_Event{kind=.Down, x=x, y=y, button=POINTER_BUTTON_PRIMARY})
	_ = process_pointer(&rt, Pointer_Event{kind=.Up, x=x, y=y, button=POINTER_BUTTON_PRIMARY})
	first, _ = build(&rt, options[:])
	testing.expect(t, context_menu_is_open(&rt) && rt.select.trigger_node == first,
		"describing a later closed Select must not steal ownership of the active popup")
	testing.expect(t, select_test_row(&rt, "Beta") != 0, "the first control's selected option should remain in its popup")
}

@(test)
test_select_navigation_skips_disabled_supports_typeahead_and_returns_one_controlled_change :: proc(t: ^testing.T) {
	rt := new_runtime(Rect{0, 0, 360, 240})
	defer destroy_runtime(&rt)
	trigger := select_test_open(&rt)
	if trigger == 0 { testing.expect(t, false, "Select trigger should be retained"); return }
	testing.expect(t, select_handle_key(&rt, .Down) && rt.select.active_key == 30,
		"Down should move from the selected item to the next enabled option")
	_, _ = select_test_build(&rt)
	testing.expect(t, rt.focused == select_test_row(&rt, "Charlie"), "active option focus should follow keyboard navigation")

	testing.expect(t, select_handle_key(&rt, .Home) && rt.select.active_key == 10, "Home should focus the first enabled option")
	_, _ = select_test_build(&rt)
	testing.expect(t, select_handle_key(&rt, .End) && rt.select.active_key == 30, "End should skip disabled trailing options")
	_, _ = select_test_build(&rt)

	testing.expect(t, select_typeahead(&rt, "b"), "text input should be consumed while the popup owns focus")
	result, _ := select_test_build(&rt)
	testing.expect(t, rt.select.active_key == 20 && rt.focused == select_test_row(&rt, "Beta"),
		"case-insensitive type-ahead should move active focus to the matching option")
	_ = select_typeahead(&rt, "c")
	result, _ = select_test_build(&rt)
	testing.expect(t, rt.select.active_key == 30 && rt.focused == select_test_row(&rt, "Charlie"),
		"type-ahead should update the active option before selection")
	testing.expect(t, select_handle_key(&rt, .Activate), "Enter should be consumed by the Select")
	result, _ = select_test_build(&rt)
	testing.expect(t, result.changed && result.selected_key == 30 && !result.open,
		"Enter should return the changed key to the application and close the popup")
	result, _ = select_test_build(&rt)
	testing.expect(t, !result.changed, "a controlled change event should be delivered exactly once")
}

@(test)
test_select_pointer_and_accessibility_activation_share_controlled_result_path :: proc(t: ^testing.T) {
	rt := new_runtime(Rect{0, 0, 360, 240})
	defer destroy_runtime(&rt)
	trigger := select_test_open(&rt)
	if trigger == 0 { testing.expect(t, false, "Select trigger should be retained"); return }
	charlie := select_test_row(&rt, "Charlie")
	if charlie == 0 { testing.expect(t, false, "Charlie option should be retained"); return }
	row := rt.nodes[charlie]
	x, y := row.bounds.x+row.bounds.w/2, row.bounds.y+row.bounds.h/2
	_ = process_pointer(&rt, Pointer_Event{kind=.Down, x=x, y=y, button=POINTER_BUTTON_PRIMARY})
	_ = process_pointer(&rt, Pointer_Event{kind=.Up, x=x, y=y, button=POINTER_BUTTON_PRIMARY})
	_, _ = select_test_build(&rt)
	result, _ := select_test_build(&rt)
	testing.expect(t, result.changed && result.selected_key == 30 && !context_menu_is_open(&rt),
		"pointer activation should close the list and return the chosen stable key")

	// Reopen and exercise the one-shot visual-node activation path used by an
	// AccessKit Select request on a realized List_Box_Option.
	_ = select_test_open(&rt)
	alpha := select_test_row(&rt, "Alpha")
	if alpha == 0 { testing.expect(t, false, "Alpha option should be retained after reopening"); return }
	rt.activation_sequence += 1
	rt.activation_node = alpha
	invalidate_root(&rt, "simulated accessibility option Select")
	_, _ = select_test_build(&rt)
	result, _ = select_test_build(&rt)
	testing.expect(t, result.changed && result.selected_key == 10 && !context_menu_is_open(&rt),
		"screen-reader option selection should use the same controlled result contract")
}

@(test)
test_select_large_list_scrolls_selected_option_into_view_and_typeahead_skips_disabled :: proc(t: ^testing.T) {
	options: [12]Select_Option
	for index in 0..<len(options) { options[index] = Select_Option{u64(index+1), fmt.tprintf("Option %02d", index+1), false} }
	options[10].disabled = true
	options[11].label = "Target"
	rt := new_runtime(Rect{0, 0, 280, 190})
	defer destroy_runtime(&rt)

	build := proc(rt: ^Runtime, options: []Select_Option) -> (result: Select_Result, trigger: Node_ID) {
		if !rt.invalidated { invalidate_root(rt, "large Select test rebuild") }
		ui, ready := begin_frame(rt)
		if !ready { return }
		container_begin_simple(&ui, .Root, label="large-select-root", key=key_string("root"), style=layout_style(.Column, width=260, height=170, padding=4))
		result = select_control(&ui, key_string("large-select"), "Large choice", options, 12)
		trigger = rt.pending[len(rt.pending)-1].description.id
		container_end(&ui)
		end_frame(&ui)
		return result, trigger
	}
	_, trigger := build(&rt, options[:])
	if trigger == 0 { testing.expect(t, false, "large Select trigger should be retained"); return }
	node := rt.nodes[trigger]
	x, y := node.bounds.x+node.bounds.w/2, node.bounds.y+node.bounds.h/2
	_ = process_pointer(&rt, Pointer_Event{kind=.Down, x=x, y=y, button=POINTER_BUTTON_PRIMARY})
	_ = process_pointer(&rt, Pointer_Event{kind=.Up, x=x, y=y, button=POINTER_BUTTON_PRIMARY})
	_, _ = build(&rt, options[:])
	region := scroll_region_state(&rt, rt.select.scroll_node)
	selected := select_test_row(&rt, "Target")
	testing.expect(t, context_menu_is_open(&rt) && region.max_scroll_y > 0,
		"a long option collection should use a clipped, scrollable popup")
	if selected != 0 {
		row := rt.nodes[selected]
		testing.expect(t, row.bounds.y >= region.viewport_bounds.y && row.bounds.y+row.bounds.h <= region.viewport_bounds.y+region.viewport_bounds.h,
			"the selected option should be revealed in the popup viewport even when it is near the end")
	}
	testing.expect(t, select_handle_key(&rt, .Home), "Home should navigate a scrollable Select")
	_, _ = build(&rt, options[:])
	testing.expect(t, select_typeahead(&rt, "target"), "type-ahead should accept a full committed string")
	_, _ = build(&rt, options[:])
	testing.expect(t, rt.select.active_key == 12, "type-ahead should find the enabled matching item after a disabled item")
	target := select_test_row(&rt, "Target")
	region = scroll_region_state(&rt, rt.select.scroll_node)
	if target != 0 {
		row := rt.nodes[target]
		visible := row.bounds.y >= region.viewport_bounds.y && row.bounds.y+row.bounds.h <= region.viewport_bounds.y+region.viewport_bounds.h
		testing.expect(t, visible, fmt.tprintf(
			"type-ahead should reveal the newly active option (active=%v index=%d row=%v viewport=%v offset=%v)",
			rt.select.active_key, rt.select.active_index, row.bounds, region.viewport_bounds, region.offset_y,
		))
	}
}

select_test_build_options :: proc(rt: ^Runtime, options: []Select_Option) -> (result: Select_Result, trigger: Node_ID) {
	if !rt.invalidated { invalidate_root(rt, "Select scroll retention test rebuild") }
	ui, ready := begin_frame(rt)
	if !ready { return }
	container_begin(&ui, .Root, key=key_string("select-scroll-root"), style=layout_style(.Column))
	result = select_control(&ui, key_string("select-scroll-choice"), "Choice", options, 1)
	trigger = rt.pending[len(rt.pending)-1].description.id
	container_end(&ui)
	end_frame(&ui)
	return
}

select_test_settle_options :: proc(rt: ^Runtime, options: []Select_Option) {
	for _ in 0..<16 {
		if rt.invalidated {
			_, _ = select_test_build_options(rt, options)
			continue
		}
		ui, ready := begin_presentation_frame(rt)
		if ready {
			end_presentation_frame(&ui)
			continue
		}
		return
	}
}

select_test_group_header :: proc(rt: ^Runtime, label: string) -> Node_ID {
	for id in rt.order {
		if node, ok := rt.nodes[id]; ok && node.active && node.kind == .Text && node.text == label && node.parent != 0 {
			if parent, parent_ok := rt.nodes[node.parent]; parent_ok && parent.kind == .Virtual_List { return id }
		}
	}
	return 0
}

select_test_build_groups :: proc(rt: ^Runtime, groups: []Select_Group, selected_key: u64) -> (result: Select_Result, trigger: Node_ID) {
	if !rt.invalidated { invalidate_root(rt, "grouped Select test rebuild") }
	ui, build := begin_frame(rt)
	if !build { return }
	container_begin_simple(&ui, .Root, label="grouped-select-root", key=key_string("root"),
		style=layout_style(.Column, width=300, height=240, gap=8, padding=10))
	result = select_control_grouped(&ui, key_string("grouped-choice"), "Snap to", groups, selected_key)
	trigger = rt.pending[len(rt.pending)-1].description.id
	container_end(&ui)
	end_frame(&ui)
	return
}

select_test_open_groups :: proc(rt: ^Runtime, groups: []Select_Group, selected_key: u64) -> (trigger: Node_ID) {
	_, trigger = select_test_build_groups(rt, groups, selected_key)
	if trigger == 0 { return }
	if node, ok := rt.nodes[trigger]; ok && !node.disabled {
		x := node.bounds.x+node.bounds.w/2
		y := node.bounds.y+node.bounds.h/2
		_ = process_pointer(rt, Pointer_Event{kind=.Down, x=x, y=y, button=POINTER_BUTTON_PRIMARY})
		_ = process_pointer(rt, Pointer_Event{kind=.Up, x=x, y=y, button=POINTER_BUTTON_PRIMARY})
	}
	_, trigger = select_test_build_groups(rt, groups, selected_key)
	return
}

@(test)
test_select_grouped_options_render_headers_navigate_across_groups_and_select :: proc(t: ^testing.T) {
	snap := [3]Select_Option{{key=10, label="Alpha"}, {key=20, label="Beta"}, {key=30, label="Charlie"}}
	playback := [3]Select_Option{{key=40, label="Delta"}, {key=50, label="Echo"}, {key=60, label="Fox", disabled=true}}
	ungrouped_options := [1]Select_Option{{key=70, label="Ungrouped"}}
	groups := [3]Select_Group{
		{label="Snap", options=snap[:]},
		{label="Playback", options=playback[:]},
		{options=ungrouped_options[:]},
	}
	rt := new_runtime(Rect{0, 0, 360, 260})
	defer destroy_runtime(&rt)
	trigger := select_test_open_groups(&rt, groups[:], 20)
	if trigger == 0 || !context_menu_is_open(&rt) {
		testing.expect(t, false, "grouped Select should open its owned listbox")
		return
	}
	snap_header := select_test_group_header(&rt, "Snap")
	playback_header := select_test_group_header(&rt, "Playback")
	alpha := select_test_row(&rt, "Alpha")
	beta := select_test_row(&rt, "Beta")
	charlie := select_test_row(&rt, "Charlie")
	delta := select_test_row(&rt, "Delta")
	ungrouped := select_test_row(&rt, "Ungrouped")
	testing.expect(t, snap_header != 0 && playback_header != 0 && alpha != 0 && beta != 0 && charlie != 0 && delta != 0 && ungrouped != 0,
		"labeled groups should add header rows without hiding any grouped or unlabeled option")
	testing.expect(t, rt.nodes[snap_header].bounds.y < rt.nodes[alpha].bounds.y &&
		rt.nodes[alpha].bounds.y < rt.nodes[beta].bounds.y &&
		rt.nodes[beta].bounds.y < rt.nodes[playback_header].bounds.y &&
		rt.nodes[playback_header].bounds.y < rt.nodes[delta].bounds.y &&
		rt.nodes[delta].bounds.y < rt.nodes[ungrouped].bounds.y,
		"popup rows should follow declared group order with contiguous options under each header")
	testing.expect(t, !rt.nodes[snap_header].focusable && !rt.nodes[snap_header].hovered,
		"group headers should stay noninteractive and out of keyboard focus order")

	listbox, listbox_found := semantic_node_lookup(&rt, rt.select.list_semantic_id)
	snap_group, snap_group_found := semantic_node_lookup(&rt, select_group_semantic_id(trigger, 0))
	playback_group, playback_group_found := semantic_node_lookup(&rt, select_group_semantic_id(trigger, 1))
	beta_semantic, beta_found := semantic_node_lookup(&rt, rt.select.option_semantic_ids[1])
	charlie_semantic, charlie_found := semantic_node_lookup(&rt, rt.select.option_semantic_ids[2])
	ungrouped_semantic, ungrouped_found := semantic_node_lookup(&rt, rt.select.option_semantic_ids[6])
	testing.expect(t, listbox_found && listbox.role == .List_Box && listbox.logical_count == 7,
		"the grouped List_Box should count options, not group headers")
	testing.expect(t, snap_group_found && snap_group.role == .Group && snap_group.label == "Snap" &&
		snap_group.parent == rt.select.list_semantic_id && playback_group_found && playback_group.label == "Playback",
		"each labeled group should publish a named Group under the List_Box")
	testing.expect(t, beta_found && beta_semantic.role == .List_Box_Option &&
		beta_semantic.parent == select_group_semantic_id(trigger, 0) &&
		semantic_states_has(beta_semantic.states, .Selected) && semantic_actions_has(beta_semantic.actions, .Select),
		"options should be children of their group while retaining the controlled selected state")
	testing.expect(t, charlie_found && charlie_semantic.parent == select_group_semantic_id(trigger, 0) &&
		ungrouped_found && ungrouped_semantic.parent == rt.select.list_semantic_id,
		"options in unlabeled groups should remain direct List_Box children")

	testing.expect(t, select_handle_key(&rt, .Down) && rt.select.active_key == 30,
		"Down should cross from the last option of one group to the first option of the next")
	_, _ = select_test_build_groups(&rt, groups[:], 20)
	testing.expect(t, rt.focused == select_test_row(&rt, "Charlie"),
		"focus should land on the next group's option rather than its header")
	testing.expect(t, select_handle_key(&rt, .Up) && rt.select.active_key == 20,
		"Up should cross the same group boundary in reverse")
	_, _ = select_test_build_groups(&rt, groups[:], 20)
	testing.expect(t, select_handle_key(&rt, .Home) && rt.select.active_key == 10,
		"Home should find the first enabled option across headers")
	_, _ = select_test_build_groups(&rt, groups[:], 20)
	testing.expect(t, select_handle_key(&rt, .End) && rt.select.active_key == 70,
		"End should find the last enabled option and skip disabled group members")
	_, _ = select_test_build_groups(&rt, groups[:], 20)

	testing.expect(t, select_typeahead(&rt, "d"), "type-ahead should accept text in grouped Select")
	result, _ := select_test_build_groups(&rt, groups[:], 20)
	testing.expect(t, rt.select.active_key == 40 && rt.focused == select_test_row(&rt, "Delta") && !result.changed,
		"type-ahead should match later groups without committing a controlled change")
	testing.expect(t, select_handle_key(&rt, .Activate), "Enter should activate the grouped active option")
	result, _ = select_test_build_groups(&rt, groups[:], 20)
	testing.expect(t, result.changed && result.selected_key == 40 && !result.open && result.valid,
		"Enter should return the stable key of the option chosen across a group boundary")
	testing.expect(t, rt.focused == trigger,
		"closing a grouped Select should restore focus to its trigger")
}

@(test)
test_select_grouped_pointer_selection_reveal_and_disabled_groups :: proc(t: ^testing.T) {
	group_a: [8]Select_Option
	group_b: [8]Select_Option
	for index in 0..<8 {
		group_a[index] = Select_Option{key=u64(100+index), label=fmt.tprintf("A%02d", index)}
		group_b[index] = Select_Option{key=u64(200+index), label=fmt.tprintf("B%02d", index)}
	}
	group_b[7].disabled = true
	groups := [3]Select_Group{
		{label="Group A", options=group_a[:]},
		{label="Group B", options=group_b[:]},
		{label="Empty group"},
	}
	rt := new_runtime(Rect{0, 0, 300, 220})
	defer destroy_runtime(&rt)
	trigger := select_test_open_groups(&rt, groups[:], 206)
	if trigger == 0 || !context_menu_is_open(&rt) {
		testing.expect(t, false, "long grouped Select should open")
		return
	}
	testing.expect(t, select_test_group_header(&rt, "Empty group") == 0,
		"empty groups should not leave a dangling header row")
	region := scroll_region_state(&rt, rt.select.scroll_node)
	selected := select_test_row(&rt, "B06")
	testing.expect(t, region.max_scroll_y > 0 && selected != 0,
		"a grouped list longer than its panel should be scrollable")
	if selected != 0 {
		row := rt.nodes[selected]
		testing.expect(t, row.bounds.y >= region.viewport_bounds.y && row.bounds.y+row.bounds.h <= region.viewport_bounds.y+region.viewport_bounds.h,
			"the controlled selected option should be revealed inside a later group")
	}
	testing.expect(t, rt.select.option_disabled[15],
		"a disabled option inside an enabled group should stay disabled")
	b07 := select_test_row(&rt, "B07")
	testing.expect(t, b07 != 0 && rt.nodes[b07].disabled,
		"disabled options in a group should remain present but noninteractive")

	testing.expect(t, rt.select.option_keys[8] == 200 && rt.select.option_row[8] == 10,
		"an option row index should include the preceding labeled group header")
	testing.expect(t, select_handle_key(&rt, .Home), "Home should navigate the long grouped list")
	_, _ = select_test_build_groups(&rt, groups[:], 206)
	testing.expect(t, select_typeahead(&rt, "b03"),
		"type-ahead should match prefixes inside a later group")
	_, _ = select_test_build_groups(&rt, groups[:], 206)
	target := select_test_row(&rt, "B03")
	if target == 0 { testing.expect(t, false, "type-ahead should reveal B03"); return }
	row := rt.nodes[target]
	x, y := row.bounds.x+row.bounds.w/2, row.bounds.y+row.bounds.h/2
	_ = process_pointer(&rt, Pointer_Event{kind=.Down, x=x, y=y, button=POINTER_BUTTON_PRIMARY})
	_ = process_pointer(&rt, Pointer_Event{kind=.Up, x=x, y=y, button=POINTER_BUTTON_PRIMARY})
	_, _ = select_test_build_groups(&rt, groups[:], 206)
	result, _ := select_test_build_groups(&rt, groups[:], 206)
	testing.expect(t, result.changed && result.selected_key == 203 && !context_menu_is_open(&rt), fmt.tprintf(
		"pointer activation inside a later group should return key 203 (result=%v active=%v open=%v)",
		result, rt.select.active_key, context_menu_is_open(&rt),
	))
}

@(test)
test_select_grouped_validation_disabled_groups_and_flat_compatibility :: proc(t: ^testing.T) {
	enabled := [2]Select_Option{{key=1, label="One"}, {key=2, label="Two"}}
	unavailable := [2]Select_Option{{key=3, label="Three"}, {key=4, label="Four"}}
	rt := new_runtime(Rect{0, 0, 320, 240})
	defer destroy_runtime(&rt)
	groups := [2]Select_Group{
		{label="Enabled", options=enabled[:]},
		{label="Unavailable", options=unavailable[:], disabled=true},
	}
	_, trigger := select_test_build_groups(&rt, groups[:], 1)
	testing.expect(t, trigger != 0 && rt.select.option_count == 4 && rt.select.option_disabled[2] && rt.select.option_disabled[3],
		"a disabled group should disable every option it owns without removing the group")
	testing.expect(t, rt.nodes[trigger].disabled == false,
		"a Select remains enabled while at least one option is enabled")

	all_disabled := [1]Select_Group{{label="Unavailable", options=unavailable[:], disabled=true}}
	result, disabled_trigger := select_test_build_groups(&rt, all_disabled[:], 3)
	testing.expect(t, result.valid && disabled_trigger != 0 && rt.nodes[disabled_trigger].disabled && !result.open,
		"an all-disabled grouped Select should be valid but not openable")

	first_group := [1]Select_Option{{key=9, label="Nine"}}
	second_group := [1]Select_Option{{key=9, label="Nine again"}}
	duplicate := [2]Select_Group{
		{label="First", options=first_group[:]},
		{label="Second", options=second_group[:]},
	}
	result, _ = select_test_build_groups(&rt, duplicate[:], 9)
	testing.expect(t, !result.valid && rt.select.option_count == 0 && !context_menu_is_open(&rt),
		"duplicate option keys across groups should reject the whole grouped description")

	flat := [2]Select_Option{{key=1, label="Flat one"}, {key=12, label="Flat two"}}
	flat_result, flat_trigger := select_test_build_options(&rt, flat[:])
	testing.expect(t, flat_result.valid && flat_trigger != 0 && rt.select.option_count == 2 && rt.select.row_count == 2,
		"the flat API should keep its ungrouped single-row-per-option plan and source compatibility")
}

@(test)
test_select_preserves_manual_wheel_offset_across_description_rebuilds :: proc(t: ^testing.T) {
	options: [16]Select_Option
	for &option, index in options {
		option = Select_Option{u64(index+1), fmt.tprintf("Option %02d", index+1), false}
	}
	rt := new_runtime(Rect{0, 0, 300, 220})
	defer destroy_runtime(&rt)
	_, trigger := select_test_build_options(&rt, options[:])
	if trigger == 0 { testing.expect(t, false, "scroll retention Select trigger should be retained"); return }
	trigger_node := rt.nodes[trigger]
	x, y := trigger_node.bounds.x+trigger_node.bounds.w/2, trigger_node.bounds.y+trigger_node.bounds.h/2
	_ = process_pointer(&rt, Pointer_Event{kind=.Down, x=x, y=y, button=POINTER_BUTTON_PRIMARY})
	_ = process_pointer(&rt, Pointer_Event{kind=.Up, x=x, y=y, button=POINTER_BUTTON_PRIMARY})
	select_test_settle_options(&rt, options[:])
	if !context_menu_is_open(&rt) { testing.expect(t, false, "long-list Select popup should open"); return }
	scroll_id := rt.select.scroll_node
	before := scroll_region_state(&rt, scroll_id)
	if before.max_scroll_y <= 0 { testing.expect(t, false, "long option list should have a scrollable viewport"); return }
	consumed := process_scroll(&rt, Scroll_Event{
		x=before.viewport_bounds.x+before.viewport_bounds.w/2,
		y=before.viewport_bounds.y+before.viewport_bounds.h/2,
		delta_y=-4,
	})
	queued_offset := scroll_region_state(&rt, scroll_id).offset_y
	select_test_settle_options(&rt, options[:])
	settled_offset := scroll_region_state(&rt, scroll_id).offset_y
	invalidate_root(&rt, "unrelated application description while Select is scrolled")
	select_test_settle_options(&rt, options[:])
	final_offset := scroll_region_state(&rt, scroll_id).offset_y
	testing.expect(t, consumed && queued_offset > 0, "wheel input over the popup should advance its retained scroll offset")
	testing.expect(t, settled_offset == queued_offset && final_offset == queued_offset,
		"passive description rebuilds should preserve manual scrolling while the active option is unchanged")
}

@(test)
test_select_rejects_duplicate_keys_and_missing_selected_key :: proc(t: ^testing.T) {
	rt := new_runtime(Rect{0, 0, 300, 200})
	defer destroy_runtime(&rt)
	options := [2]Select_Option{{key=1, label="One"}, {key=1, label="Duplicate"}}
	ui, ready := begin_frame(&rt)
	if !ready { testing.expect(t, false, "first Select frame should build"); return }
	container_begin_simple(&ui, .Root, label="invalid-select-root", key=key_string("root"), style=layout_style())
	result := select_control(&ui, key_string("invalid"), "Invalid", options[:], 9)
	container_end(&ui)
	end_frame(&ui)
	testing.expect(t, !result.valid && !result.open && rt.select.option_count == 0,
		"invalid option identities and unrepresented selected values should not open a malformed listbox")
}

@(test)
test_popup_typeahead_matches_unicode_case_without_allocating_a_second_text_model :: proc(t: ^testing.T) {
	testing.expect(t, popup_text_has_prefix("Éclair", "é"),
		"type-ahead should compare Unicode letters without ASCII-only case handling")
	testing.expect(t, popup_text_has_prefix("日本語", "日"),
		"type-ahead should preserve exact matching for scripts without case")
}

@(test)
test_popup_typeahead_restarts_after_full_buffer_capacity :: proc(t: ^testing.T) {
	data := Popup_Typeahead_Test_Data{count=3}
	data.labels[0] = "Apple"
	data.labels[1] = "Apricot"
	data.labels[2] = "Banana"
	view := popup_typeahead_test_view(&data)
	state := Popup_Typeahead_State{}
	full_prefix: [POPUP_TYPEAHEAD_CAPACITY]u8
	for &byte in full_prefix { byte = 'x' }

	index := popup_typeahead_input(&state, view, string(full_prefix[:]), -1)
	testing.expect(t, index == -1 && state.length == POPUP_TYPEAHEAD_CAPACITY,
		"an unmatched full-length query should be retained without a match")
	index = popup_typeahead_input(&state, view, "b", 0)
	testing.expect(t, index == 2,
		"a valid new prefix should restart even when the previous query filled the buffer")
	testing.expect(t, state.length == 1 && state.bytes[0] == 'b',
		"a successful capacity restart should replace the old query with the new prefix")
}

@(test)
test_popup_typeahead_restarts_failed_prefix_and_preserves_valid_extensions :: proc(t: ^testing.T) {
	data := Popup_Typeahead_Test_Data{count=3}
	data.labels[0], data.labels[1], data.labels[2] = "Apple", "Apricot", "Banana"
	view := popup_typeahead_test_view(&data)
	state := Popup_Typeahead_State{}

	index := popup_typeahead_input(&state, view, "a", -1)
	testing.expect(t, index == 0, "the first matching prefix should select the first enabled item")
	index = popup_typeahead_input(&state, view, "b", 0)
	testing.expect(t, index == 2 && state.length == 1 && state.bytes[0] == 'b',
		"a failed accumulated prefix should restart when the new text independently matches")

	popup_typeahead_reset(&state)
	_ = popup_typeahead_input(&state, view, "a", -1)
	index = popup_typeahead_input(&state, view, "z", 0)
	testing.expect(t, index == -1 && state.length == 2 && string(state.bytes[:state.length]) == "az",
		"an unsuccessful restart should preserve the unmatched accumulated query")
}

@(test)
test_popup_typeahead_cycles_matches_skips_disabled_and_handles_empty_views :: proc(t: ^testing.T) {
	data := Popup_Typeahead_Test_Data{count=4}
	data.labels[0], data.labels[1], data.labels[2], data.labels[3] = "Apple", "Apricot", "Art", "Banana"
	view := popup_typeahead_test_view(&data)
	state := Popup_Typeahead_State{}
	index := popup_typeahead_input(&state, view, "a", 0)
	testing.expect(t, index == 1, "prefix matching should move forward from the current item")
	index = popup_typeahead_input(&state, view, "a", index)
	testing.expect(t, index == 2, "repeated matching text should cycle to the next enabled match")
	index = popup_typeahead_input(&state, view, "a", index)
	testing.expect(t, index == 0, "matching items should wrap around")

	data.disabled[1], data.disabled[2], data.disabled[3] = true, true, true
	state = {}
	index = popup_typeahead_input(&state, popup_typeahead_test_view(&data), "a", 0)
	testing.expect(t, index == 0, "disabled matches should never be proposed")
	data.disabled[0] = true
	state = {}
	index = popup_typeahead_input(&state, popup_typeahead_test_view(&data), "a", 0)
	testing.expect(t, index == -1, "an entirely disabled collection should have no type-ahead match")

	data.count = 0
	state = {}
	index = popup_typeahead_input(&state, popup_typeahead_test_view(&data), "a", 99)
	testing.expect(t, index == -1 && popup_typeahead_match(popup_typeahead_test_view(&data), 99, "a") == -1,
		"empty collections and stale indices should safely produce no match")
}

@(test)
test_popup_typeahead_unicode_prefix_and_stale_index :: proc(t: ^testing.T) {
	data := Popup_Typeahead_Test_Data{count=3}
	data.labels[0], data.labels[1], data.labels[2] = "Éclair", "École", "日本語"
	view := popup_typeahead_test_view(&data)
	state := Popup_Typeahead_State{}
	index := popup_typeahead_input(&state, view, "é", -1)
	testing.expect(t, index == 0, "type-ahead should case-fold accented Unicode code points")
	index = popup_typeahead_input(&state, view, "é", index)
	testing.expect(t, index == 1, "Unicode prefixes should cycle through multiple matching options")
	testing.expect(t, popup_typeahead_match(view, 999, "日") == 2,
		"a stale active index should restart search from the first item")
}

@(test)
test_popup_typeahead_exact_capacity_utf8_boundary_and_reset_reuse :: proc(t: ^testing.T) {
	long_label: [POPUP_TYPEAHEAD_CAPACITY]u8
	for &byte in long_label { byte = 'x' }
	data := Popup_Typeahead_Test_Data{count=2}
	data.labels[0] = string(long_label[:])
	data.labels[1] = "Éclair"
	view := popup_typeahead_test_view(&data)
	state := Popup_Typeahead_State{}
	index := popup_typeahead_input(&state, view, string(long_label[:]), -1)
	testing.expect(t, index == 0 && state.length == POPUP_TYPEAHEAD_CAPACITY,
		"exactly 64 committed bytes should fit and match")

	popup_typeahead_reset(&state)
	boundary_prefix: [POPUP_TYPEAHEAD_CAPACITY-1]u8
	for &byte in boundary_prefix { byte = 'x' }
	_ = popup_typeahead_input(&state, view, string(boundary_prefix[:]), -1)
	index = popup_typeahead_input(&state, view, "🌍", -1)
	testing.expect(t, index == -1 && state.length == POPUP_TYPEAHEAD_CAPACITY-1 && state.bytes[63] == 0,
		"a multibyte code point that cannot fit must not be split or overwrite the old query")
	popup_typeahead_reset(&state)
	_ = popup_typeahead_input(&state, view, string(boundary_prefix[:]), -1)
	index = popup_typeahead_input(&state, view, "é", -1)
	testing.expect(t, index == 1 && state.length == 2 && string(state.bytes[:state.length]) == "é",
		"a multibyte code point must not be split when it crosses the capacity boundary, and may restart a valid prefix")

	popup_typeahead_reset(&state)
	index = popup_typeahead_input(&state, view, "é", -1)
	testing.expect(t, index == 1 && state.length == 2, "a reset buffer should accept a new Unicode query")
	popup_typeahead_reset(&state)
	index = popup_typeahead_input(&state, view, "x", -1)
	testing.expect(t, index == 0 && state.length == 1,
		"reset should allow the same state value to be reused with a different query")
}

@(test)
test_popup_typeahead_is_allocation_free :: proc(t: ^testing.T) {
	data := Popup_Typeahead_Test_Data{count=2}
	data.labels[0], data.labels[1] = "Éclair", "Apple"
	view := popup_typeahead_test_view(&data)
	state := Popup_Typeahead_State{}
	base_allocator := context.allocator
	tracking: mem.Tracking_Allocator
	mem.tracking_allocator_init(&tracking, base_allocator)
	defer mem.tracking_allocator_destroy(&tracking)
	context.allocator = mem.tracking_allocator(&tracking)
	index := popup_typeahead_input(&state, view, "é", -1)
	allocation_count := len(tracking.allocation_map)
	context.allocator = base_allocator
	testing.expect(t, index == 0 && allocation_count == 0,
		"type-ahead matching should use only bounded stack and caller-owned storage")
}

@(test)
test_select_typeahead_activation_uses_match_before_next_description :: proc(t: ^testing.T) {
	options := [3]Select_Option{
		{key=1, label="Apple"},
		{key=2, label="Apricot"},
		{key=3, label="Banana"},
	}
	rt := new_runtime(Rect{0, 0, 360, 240})
	defer destroy_runtime(&rt)
	_, trigger := select_test_build_options(&rt, options[:])
	if trigger == 0 { testing.expect(t, false, "the type-ahead Select should be retained"); return }
	node := rt.nodes[trigger]
	x, y := node.bounds.x+node.bounds.w/2, node.bounds.y+node.bounds.h/2
	_ = process_pointer(&rt, Pointer_Event{kind=.Down, x=x, y=y, button=POINTER_BUTTON_PRIMARY})
	_ = process_pointer(&rt, Pointer_Event{kind=.Up, x=x, y=y, button=POINTER_BUTTON_PRIMARY})
	_, _ = select_test_build_options(&rt, options[:])

	_ = select_typeahead(&rt, "a")
	_ = select_handle_key(&rt, .Activate)
	result, _ := select_test_build_options(&rt, options[:])
	testing.expect(t, result.changed && result.selected_key == 2 && !result.open,
		"an activation delivered before another description should use the newly matched option")
}

@(test)
test_select_typeahead_repeated_matches_cycle_before_pending_activation :: proc(t: ^testing.T) {
	options := [3]Select_Option{
		{key=1, label="Apple"},
		{key=2, label="Apricot"},
		{key=3, label="Banana"},
	}
	rt := new_runtime(Rect{0, 0, 360, 240})
	defer destroy_runtime(&rt)
	_, trigger := select_test_build_options(&rt, options[:])
	if trigger == 0 { testing.expect(t, false, "the repeated-prefix Select should be retained"); return }
	node := rt.nodes[trigger]
	x, y := node.bounds.x+node.bounds.w/2, node.bounds.y+node.bounds.h/2
	_ = process_pointer(&rt, Pointer_Event{kind=.Down, x=x, y=y, button=POINTER_BUTTON_PRIMARY})
	_ = process_pointer(&rt, Pointer_Event{kind=.Up, x=x, y=y, button=POINTER_BUTTON_PRIMARY})
	_, _ = select_test_build_options(&rt, options[:])

	_ = select_typeahead(&rt, "a")
	testing.expect(t, rt.select.active_key == 2, "the first prefix should advance to Apricot")
	_ = select_typeahead(&rt, "a")
	testing.expect(t, rt.select.active_key == 1,
		"a repeated prefix should cycle from Apricot back to Apple before a description")
	_ = select_handle_key(&rt, .Activate)
	result, _ := select_test_build_options(&rt, options[:])
	testing.expect(t, !result.open && !context_menu_is_open(&rt) && result.selected_key == 1,
		"activation after repeated input should close on the last cycled item without advancing again")
}

@(test)
test_select_typeahead_dynamic_disable_and_reopen_reset :: proc(t: ^testing.T) {
	options := [3]Select_Option{
		{key=1, label="Apple"},
		{key=2, label="Apricot"},
		{key=3, label="Banana"},
	}
	rt := new_runtime(Rect{0, 0, 360, 240})
	defer destroy_runtime(&rt)
	_, trigger := select_test_build_options(&rt, options[:])
	if trigger == 0 { testing.expect(t, false, "the dynamic-options Select should be retained"); return }
	node := rt.nodes[trigger]
	x, y := node.bounds.x+node.bounds.w/2, node.bounds.y+node.bounds.h/2
	_ = process_pointer(&rt, Pointer_Event{kind=.Down, x=x, y=y, button=POINTER_BUTTON_PRIMARY})
	_ = process_pointer(&rt, Pointer_Event{kind=.Up, x=x, y=y, button=POINTER_BUTTON_PRIMARY})
	_, _ = select_test_build_options(&rt, options[:])

	_ = select_typeahead(&rt, "a")
	testing.expect(t, rt.select.active_key == 2, "type-ahead should make Apricot the logical active option immediately")
	options[1].disabled = true
	_, _ = select_test_build_options(&rt, options[:])
	testing.expect(t, rt.select.active_key == 1 && !rt.select.option_disabled[rt.select.active_index],
		"refreshing options should reconcile a newly disabled active item without replaying the old query")

	_ = select_handle_key(&rt, .Cancel)
	_, _ = select_test_build_options(&rt, options[:])
	node = rt.nodes[trigger]
	x, y = node.bounds.x+node.bounds.w/2, node.bounds.y+node.bounds.h/2
	_ = process_pointer(&rt, Pointer_Event{kind=.Down, x=x, y=y, button=POINTER_BUTTON_PRIMARY})
	_ = process_pointer(&rt, Pointer_Event{kind=.Up, x=x, y=y, button=POINTER_BUTTON_PRIMARY})
	_, _ = select_test_build_options(&rt, options[:])
	_ = select_typeahead(&rt, "p")
	_, _ = select_test_build_options(&rt, options[:])
	testing.expect(t, rt.select.active_key == 1,
		"closing and reopening should reset the previous prefix before accepting new text")
}

@(test)
test_select_ignored_full_prefix_does_not_move_focus_and_valid_input_restarts :: proc(t: ^testing.T) {
	options := [3]Select_Option{
		{key=1, label="Apple"},
		{key=2, label="Apricot"},
		{key=3, label="Banana"},
	}
	rt := new_runtime(Rect{0, 0, 360, 240})
	defer destroy_runtime(&rt)
	_, trigger := select_test_build_options(&rt, options[:])
	if trigger == 0 { testing.expect(t, false, "the bounded-prefix Select should be retained"); return }
	node := rt.nodes[trigger]
	x, y := node.bounds.x+node.bounds.w/2, node.bounds.y+node.bounds.h/2
	_ = process_pointer(&rt, Pointer_Event{kind=.Down, x=x, y=y, button=POINTER_BUTTON_PRIMARY})
	_ = process_pointer(&rt, Pointer_Event{kind=.Up, x=x, y=y, button=POINTER_BUTTON_PRIMARY})
	_, _ = select_test_build_options(&rt, options[:])

	full_prefix: [POPUP_TYPEAHEAD_CAPACITY]u8
	for &byte in full_prefix { byte = 'x' }
	_ = select_typeahead(&rt, string(full_prefix[:]))
	_, _ = select_test_build_options(&rt, options[:])
	testing.expect(t, rt.select.active_key == 1,
		"an unmatched accepted prefix should leave active focus unchanged during reconciliation")
	_ = select_typeahead(&rt, "z")
	_, _ = select_test_build_options(&rt, options[:])
	testing.expect(t, rt.select.active_key == 1,
		"input ignored at capacity must not replay the previous query or move focus during reconciliation")

	_ = select_typeahead(&rt, "b")
	testing.expect(t, rt.select.active_key == 3,
		"a matching character should restart a full unmatched prefix immediately")
	_, _ = select_test_build_options(&rt, options[:])
	testing.expect(t, rt.select.active_key == 3 && rt.focused == select_test_row(&rt, "Banana"),
		"the capacity restart should remain the active focused option after reconciliation")
}

Popup_Typeahead_Test_Data :: struct {
	labels:   [8]string,
	disabled: [8]bool,
	count:    int,
}

@(private)
popup_typeahead_test_enabled :: proc(data: rawptr, index: int) -> bool {
	items := cast(^Popup_Typeahead_Test_Data)data
	return items != nil && index >= 0 && index < items.count && !items.disabled[index]
}

@(private)
popup_typeahead_test_label :: proc(data: rawptr, index: int) -> string {
	items := cast(^Popup_Typeahead_Test_Data)data
	if items == nil || index < 0 || index >= items.count { return "" }
	return items.labels[index]
}

@(private)
popup_typeahead_test_view :: proc(data: ^Popup_Typeahead_Test_Data) -> Popup_Item_View {
	return Popup_Item_View{
		navigation=Roving_View{count=data.count, enabled=popup_typeahead_test_enabled, data=rawptr(data)},
		label=popup_typeahead_test_label,
	}
}

@(test)
test_end_frame_unbalanced_cleanup_clears_all_identity_scope_stacks :: proc(t: ^testing.T) {
	rt := new_runtime(Rect{0, 0, 320, 200})
	defer destroy_runtime(&rt)
	ui, ready := begin_frame(&rt)
	if !ready {
		testing.expect(t, false, "identity cleanup fixture should begin a frame")
		return
	}
	container_begin_simple(&ui, .Root, label="identity-cleanup-root", key=key_string("root"), style=layout_style(width=300, height=180))
	_ = key_scope_begin_key(&ui, key_string("extra-scope"), Source_Site{})
	// This intentionally closes only the nested identity scope while leaving
	// the root scope active, exercising end_frame's invalid-description reset.
	container_end(&ui)
	end_frame(&ui)

	testing.expect(t, rt.hard_error, "end_frame should diagnose the unbalanced identity scope")
	testing.expect(t, len(rt.identity_stack) == 0 && len(rt.identity_labels) == 0 &&
		len(rt.identity_key_u64) == 0 && len(rt.identity_key_numeric) == 0 &&
		len(rt.identity_key_kind) == 0 && len(rt.identity_key_pair) == 0,
		"error recovery should clear every parallel identity stack so a retained overlay cannot index stale metadata")
}
