#+build !js
package alicorn

import "core:testing"

context_menu_test_find :: proc(rt: ^Runtime, label: string, kind: Node_Kind) -> Node_ID {
	for id in rt.order {
		if node, ok := rt.nodes[id]; ok && node.active && node.kind == kind && node.label == label { return id }
	}
	return 0
}

context_menu_test_build :: proc(rt: ^Runtime, theme: Style_Theme_ID = DEFAULT_STYLE_THEME_ID) -> (action: Action_ID, opener: Node_ID) {
	ui, should_build := begin_frame(rt)
	if !should_build { return }
	container_begin_simple(&ui, .Root, label="context-menu-test-root", key=key_string("root"), style=layout_style())
	theme_scope := style_environment_push(&ui, Style_Environment{theme=theme})
	opener, _ = button_ex(&ui, "Workspace row", key="workspace-row", style=layout_style(width=180, height=32))
	container_end(&ui)
	if context_menu_is_open(rt) {
		if context_menu_begin(&ui, key_string("context-menu-test"), width=180, item_height=28) {
			context_menu_item(&ui, Action_ID(11), "Rename")
			context_menu_separator(&ui)
			context_menu_item(&ui, Action_ID(12), "Unavailable", enabled=false)
			context_menu_item(&ui, Action_ID(13), "Move to Trash")
			action = context_menu_end(&ui)
		}
	}
	style_environment_pop(&ui, theme_scope)
	end_frame(&ui)
	return
}

context_menu_test_build_count :: proc(rt: ^Runtime, item_count: int) {
	ui, should_build := begin_frame(rt)
	if !should_build { return }
	container_begin_simple(&ui, .Root, label="context-menu-test-root", key=key_string("root"), style=layout_style())
	container_end(&ui)
	if context_menu_is_open(rt) {
		if context_menu_begin(&ui, key_string("context-menu-test"), width=180, item_height=28) {
			labels := [3]string{"First", "Second", "Third"}
			for index := 0; index < min(item_count, len(labels)); index += 1 {
				context_menu_item(&ui, Action_ID(100+index), labels[index])
			}
			_ = context_menu_end(&ui)
		}
	}
	end_frame(&ui)
}

@(test)
test_context_menu_panel_and_separator_use_active_theme :: proc(t: ^testing.T) {
	rt := new_runtime(Rect{0, 0, 400, 300})
	defer destroy_runtime(&rt)
	theme := DEFAULT_STYLE_THEME
	theme.colors[int(Style_Color_Role.Surface)] = Color{0.83, 0.17, 0.26, 1}
	theme.colors[int(Style_Color_Role.Border)] = Color{0.21, 0.81, 0.37, 1}
	theme_id := style_theme_register(&rt, theme)
	testing.expect(t, theme_id != 0, "context-menu test theme should register")
	if theme_id == 0 { return }
	_, opener := context_menu_test_build(&rt)
	if opener == 0 { testing.expect(t, false, "test workspace row should be retained"); return }
	_ = context_menu_open(&rt, Rect{120, 80, 0, 0}, opener)
	_, _ = context_menu_test_build(&rt, theme_id)
	panel := rt.nodes[rt.context_menu.panel]
	separator_line_id := context_menu_test_find(&rt, "context-menu-separator-line", .Container)
	if separator_line_id == 0 { testing.expect(t, false, "the themed context menu should retain its separator line"); return }
	separator_line := rt.nodes[separator_line_id]
	testing.expect(t, panel.color == theme.colors[int(Style_Color_Role.Surface)] &&
		panel.style_environment.theme == theme_id,
		"the popup panel should resolve its background through the active theme Surface role")
	testing.expect(t, separator_line.color == theme.colors[int(Style_Color_Role.Border)] &&
		separator_line.style_environment.theme == theme_id,
		"the separator should resolve its line through the active theme Border role")
}

@(test)
test_context_menu_row_feedback_uses_theme_and_never_leaks_between_states :: proc(t: ^testing.T) {
	rt := new_runtime(Rect{0, 0, 400, 300})
	defer destroy_runtime(&rt)
	theme := DEFAULT_STYLE_THEME
	theme.colors[int(Style_Color_Role.Accent_Hover)] = Color{0.08, 0.82, 0.40, 1}
	theme.colors[int(Style_Color_Role.Accent_Pressed)] = Color{0.92, 0.24, 0.16, 1}
	theme_id := style_theme_register(&rt, theme)
	if theme_id == 0 { testing.expect(t, false, "menu feedback theme should register"); return }
	_, opener := context_menu_test_build(&rt)
	if opener == 0 { testing.expect(t, false, "menu feedback opener should be retained"); return }
	_ = context_menu_open(&rt, Rect{120, 80, 0, 0}, opener)
	_, _ = context_menu_test_build(&rt, theme_id)
	first := context_menu_test_find(&rt, "Rename", .Button)
	disabled := context_menu_test_find(&rt, "Unavailable", .Button)
	if first == 0 || disabled == 0 { testing.expect(t, false, "enabled and disabled menu rows should be retained"); return }
	node := rt.nodes[first]
	environment := node.style_environment
	row_bounds := node.bounds
	row_center_x := row_bounds.x + row_bounds.w/2
	row_center_y := row_bounds.y + row_bounds.h/2

	idle := style_button_resolve_retained(&rt, node, Button_Visual_State{})
	selected := style_button_resolve_retained(&rt, node, Button_Visual_State{selected=true})
	hovered := style_button_resolve_retained(&rt, node, Button_Visual_State{hovered=true})
	hover_exit := style_button_resolve_retained(&rt, node, Button_Visual_State{})
	base_hover := style_button_resolve(&rt, environment, .Quiet, Button_Visual_State{hovered=true})
	base_hover.surface.a = 1
	expected_hover := style_color_mix(base_hover.surface, style_environment_color(&rt, environment, .Accent_Hover), 0.26)
	testing.expect(t, idle.surface.a == 0, "an unselected resting menu row should remain visually quiet")
	testing.expect(t, selected.surface.a > 0 && selected.surface != idle.surface,
		"a selected Select option should retain its persistent selection treatment")
	testing.expect(t, hovered.surface == expected_hover && hovered.surface != idle.surface,
		"pointer hover should use a visible, theme-local Accent_Hover wash")

	rt.focus_visible = true
	keyboard := style_button_resolve_retained(&rt, node, Button_Visual_State{focused=true, hovered=true})
	base_keyboard := style_button_resolve(&rt, environment, .Quiet, Button_Visual_State{focused=true, hovered=true})
	base_keyboard.surface.a = 1
	expected_keyboard := style_color_mix(base_keyboard.surface, style_environment_color(&rt, environment, .Accent_Hover), 0.44)
	pressed := style_button_resolve_retained(&rt, node, Button_Visual_State{pressed=true, hovered=true})
	base_pressed := style_button_resolve(&rt, environment, .Quiet, Button_Visual_State{pressed=true, hovered=true})
	base_pressed.surface.a = 1
	expected_pressed := style_color_mix(base_pressed.surface, style_environment_color(&rt, environment, .Accent_Pressed), 0.68)
	testing.expect(t, keyboard.surface == expected_keyboard && keyboard.surface != hovered.surface,
		"keyboard-active feedback should be distinct from pointer hover")
	testing.expect(t, pressed.surface == expected_pressed && pressed.surface != keyboard.surface,
		"pressed feedback should use the stronger Accent_Pressed treatment")
	press_release := style_button_resolve_retained(&rt, node, Button_Visual_State{})
	outside_quiet := Node{button_variant=.Quiet, style_environment=environment}
	outside_base := style_button_resolve(&rt, environment, .Quiet, Button_Visual_State{hovered=true})
	outside_result := style_context_menu_button_feedback(
		&rt, &outside_quiet, Button_Visual_State{hovered=true}, outside_base,
	)
	testing.expect(t, hover_exit.surface == idle.surface && press_release.surface == idle.surface,
		"pointer exit and press release should restore the resting menu-row paint")
	testing.expect(t, outside_result == outside_base,
		"menu feedback must not change Quiet buttons outside a popup")
	testing.expect(t, node.bounds == row_bounds && hit_test(&rt, row_center_x, row_center_y) == first,
		"state styling must preserve the row's layout bounds and hit geometry")

	disabled_node := rt.nodes[disabled]
	disabled_style := style_button_resolve_retained(&rt, disabled_node, Button_Visual_State{hovered=true, disabled=true})
	disabled_base := style_button_resolve(&rt, disabled_node.style_environment, .Quiet, Button_Visual_State{hovered=true, disabled=true})
	testing.expect(t, disabled_style == disabled_base,
		"disabled menu rows must keep their theme's disabled appearance without receiving interactive hover feedback")

	updated_theme := theme
	updated_theme.colors[int(Style_Color_Role.Accent_Hover)] = Color{0.12, 0.28, 0.94, 1}
	testing.expect(t, style_theme_replace(&rt, theme_id, updated_theme) == .Replaced,
		"the scoped menu theme should support live replacement")
	updated_hover := style_button_resolve_retained(&rt, node, Button_Visual_State{hovered=true})
	updated_base := style_button_resolve(&rt, environment, .Quiet, Button_Visual_State{hovered=true})
	updated_base.surface.a = 1
	updated_expected := style_color_mix(updated_base.surface, updated_theme.colors[int(Style_Color_Role.Accent_Hover)], 0.26)
	testing.expect(t, updated_hover.surface == updated_expected && updated_hover.surface != hovered.surface,
		"theme replacement must refresh menu feedback without retaining a stale cached color")
}

@(test)
test_context_menu_placement_flips_and_clamps_to_viewport :: proc(t: ^testing.T) {
	viewport := Rect{10, 20, 100, 80}
	point_anchor := Rect{103, 95, 0, 0}
	placed := context_menu_placement(viewport, point_anchor, 50, 40, margin=5)
	testing.expect(t, placed.x == 55 && placed.y == 55 && placed.w == 50 && placed.h == 40,
		"a pointer-anchored menu should flip left and above when the preferred sides do not fit")
	for_anchor := Rect{75, 80, 25, 15}
	placed = context_menu_placement(viewport, for_anchor, 90, 90, margin=5)
	testing.expect(t, placed.x == 15 && placed.y == 25 && placed.w == 90 && placed.h == 70,
		"oversized menus should be clamped inside the safe viewport")
}

@(test)
test_context_menu_navigation_skips_disabled_items_and_dispatches_action :: proc(t: ^testing.T) {
	rt := new_runtime(Rect{0, 0, 400, 300})
	defer destroy_runtime(&rt)
	_, opener := context_menu_test_build(&rt)
	testing.expect(t, opener != 0, "test workspace row should be retained")
	if opener == 0 { return }
	testing.expect(t, context_menu_open(&rt, Rect{380, 280, 0, 0}, opener), "application should be able to open a menu at a pointer point")
	action, _ := context_menu_test_build(&rt)
	testing.expect(t, action == 0 && context_menu_is_open(&rt), "a menu with no activation should remain open")
	menu_semantic_id := semantic_visual_id(rt.context_menu.panel)
	menu_semantic, menu_semantic_found := semantic_node_lookup(&rt, menu_semantic_id)
	testing.expect(t, menu_semantic_found && menu_semantic.role == .Menu &&
		menu_semantic.is_collection && menu_semantic.logical_count == 3 &&
		semantic_actions_has(menu_semantic.actions, .Dismiss),
		"generic transient menus publish a dismissible Menu collection")
	first := context_menu_test_find(&rt, "Rename", .Button)
	disabled := context_menu_test_find(&rt, "Unavailable", .Button)
	last := context_menu_test_find(&rt, "Move to Trash", .Button)
	separator := context_menu_test_find(&rt, "context-menu-separator-slot", .Container)
	separator_line := context_menu_test_find(&rt, "context-menu-separator-line", .Container)
	panel := rt.nodes[rt.context_menu.panel]
	testing.expect(t, first != 0 && disabled != 0 && last != 0, "all menu commands should be retained")
	testing.expect(t, separator != 0 && separator_line != 0, "the separator should use a transparent spacing slot and a separate line")
	if first == 0 || disabled == 0 || last == 0 || separator == 0 || separator_line == 0 { return }
	first_semantic, first_semantic_found := semantic_node_lookup(&rt, semantic_visual_id(first))
	disabled_semantic, disabled_semantic_found := semantic_node_lookup(&rt, semantic_visual_id(disabled))
	last_semantic, last_semantic_found := semantic_node_lookup(&rt, semantic_visual_id(last))
	testing.expect(t, first_semantic_found && first_semantic.role == .Menu_Item &&
		first_semantic.parent == menu_semantic_id && first_semantic.collection_id == menu_semantic_id &&
		first_semantic.position_in_set == 0 && first_semantic.size_of_set == 3 &&
		semantic_actions_has(first_semantic.actions, .Press),
		"an enabled generic item publishes Menu_Item semantics in the menu collection")
	testing.expect(t, disabled_semantic_found && disabled_semantic.role == .Menu_Item &&
		disabled_semantic.parent == menu_semantic_id && disabled_semantic.collection_id == menu_semantic_id &&
		disabled_semantic.position_in_set == 1 && disabled_semantic.size_of_set == 3 &&
		semantic_states_has(disabled_semantic.states, .Disabled) &&
		!semantic_actions_has(disabled_semantic.actions, .Press),
		"a disabled item retains its collection position without advertising Press")
	testing.expect(t, last_semantic_found && last_semantic.role == .Menu_Item &&
		last_semantic.position_in_set == 2 && last_semantic.size_of_set == 3,
		"separators do not create holes in the menu-item positions")
	separator_slot_node := rt.nodes[separator]
	separator_line_node := rt.nodes[separator_line]
	testing.expect(t, !separator_slot_node.paint_background, "separator spacing should not paint a filled band")
	testing.expect(t, separator_slot_node.bounds.h == CONTEXT_MENU_DEFAULT_SEPARATOR_HEIGHT && separator_line_node.bounds.h == 1,
		"separator should preserve breathing room while drawing only a one-pixel line")
	testing.expect(t, separator_line_node.bounds.x > separator_slot_node.bounds.x && separator_line_node.bounds.x+separator_line_node.bounds.w < separator_slot_node.bounds.x+separator_slot_node.bounds.w,
		"separator line should be inset from the menu edges")
	button_paints := 0
	for command in rt.nodes[first].paint {
		if color, ok := paint_surface_color(command); ok && rect_equal(command.bounds, rt.nodes[first].bounds) && color.a > 0 { button_paints += 1 }
	}
	testing.expect(t, button_paints == 1, "keyboard focus on a menu item should use a row highlight without the ordinary button outline")
	panel_outline_segments := 0
	for command in panel.paint {
		if paint_command_is_surface(command) && !rect_equal(command.bounds, panel.bounds) { panel_outline_segments += 1 }
	}
	testing.expect(t, panel_outline_segments == 4, "the popup should have a subtle four-sided border")
	testing.expect(t, rt.focused == first, "opening should focus the first enabled menu item")
	testing.expect(t, panel.clip.x == rt.viewport.x && panel.clip.y == rt.viewport.y && panel.clip.w == rt.viewport.w && panel.clip.h == rt.viewport.h,
		"the top-level popup should escape clipping from the invoking workspace pane")
	testing.expect(t, panel.bounds.x+panel.bounds.w <= rt.viewport.x+rt.viewport.w && panel.bounds.y+panel.bounds.h <= rt.viewport.y+rt.viewport.h,
		"the popup panel should remain within the viewport")
	testing.expect(t, context_menu_handle_key(&rt, .Down), "menu navigation should consume Down")
	testing.expect(t, rt.focused == last, "Down should skip both the separator and disabled item")
	testing.expect(t, !rt.invalidated, "moving menu focus should repaint retained state without rebuilding the application")
	testing.expect(t, context_menu_handle_key(&rt, .Activate), "menu activation should consume Enter")
	action, _ = context_menu_test_build(&rt)
	testing.expect(t, action == Action_ID(13), "activation should return the selected semantic Action_ID exactly once")
	testing.expect(t, !context_menu_is_open(&rt), "activating a command should close the menu")
	testing.expect(t, rt.focused == opener, "closing should restore focus to the invoking control")
	_, _ = context_menu_test_build(&rt)
	testing.expect(t, !rt.context_menu.dismissed, "the old popup should stop blocking input after it is retired")
	_, menu_retained := semantic_node_lookup(&rt, menu_semantic_id)
	_, item_retained := semantic_node_lookup(&rt, semantic_visual_id(first))
	testing.expect(t, !menu_retained && !item_retained,
		"dismissal retires the popup collection and its menu-item semantics")
}

@(test)
test_context_menu_collection_size_tracks_changed_retained_rows :: proc(t: ^testing.T) {
	rt := new_runtime(Rect{0, 0, 400, 300})
	defer destroy_runtime(&rt)
	_, opener := context_menu_test_build(&rt)
	if opener == 0 { testing.expect(t, false, "test workspace row should be retained"); return }
	_ = context_menu_open(&rt, Rect{120, 80, 0, 0}, opener)
	context_menu_test_build_count(&rt, 3)
	menu_id := semantic_visual_id(rt.context_menu.panel)
	first := context_menu_test_find(&rt, "First", .Button)
	first_before, first_before_found := semantic_node_lookup(&rt, semantic_visual_id(first))
	_, menu_before_found := semantic_node_lookup(&rt, menu_id)
	if !testing.expect(t, first != 0 && first_before_found && menu_before_found && first_before.size_of_set == 3,
		"the first description should publish the original three-row set size") { return }

	invalidate_root(&rt, "context menu contents changed")
	context_menu_test_build_count(&rt, 1)
	first_after, first_after_found := semantic_node_lookup(&rt, semantic_visual_id(first))
	menu_after, menu_after_found := semantic_node_lookup(&rt, menu_id)
	second := context_menu_test_find(&rt, "Second", .Button)
	_, stale_item_retained := semantic_node_lookup(&rt, semantic_visual_id(second))
	testing.expect(t, first_after_found && first_after.size_of_set == 1,
		"a retained menu row uses the current collection count")
	testing.expect(t, menu_after_found && menu_after.logical_count == 1,
		"the retained menu collection publishes its new logical count")
	testing.expect(t, !stale_item_retained,
		"the removed menu row is retired from semantic publication")
}

@(test)
test_context_menu_outside_click_is_consumed_and_restores_focus :: proc(t: ^testing.T) {
	rt := new_runtime(Rect{0, 0, 400, 300})
	defer destroy_runtime(&rt)
	_, opener := context_menu_test_build(&rt)
	if opener == 0 { testing.expect(t, false, "test workspace row should be retained"); return }
	_ = context_menu_open(&rt, Rect{120, 80, 0, 0}, opener)
	_, _ = context_menu_test_build(&rt)
	root := rt.context_menu.overlay
	target := process_pointer(&rt, Pointer_Event{kind=.Down, x=10, y=10, button=POINTER_BUTTON_PRIMARY})
	testing.expect(t, target == root, "an outside press should hit the popup blocker rather than a workspace control")
	testing.expect(t, context_menu_pointer_consumed(&rt), "outside dismissal must be reported as consumed to the native host")
	testing.expect(t, !context_menu_is_open(&rt), "outside press should dismiss the menu")
	testing.expect(t, rt.focused == opener, "outside dismissal should restore the invoking focus owner")
	_, _ = context_menu_test_build(&rt)
	testing.expect(t, hit_test(&rt, 10, 10) == opener, "after dismissal the invoking workspace control should be revealed")
}

@(test)
test_context_menu_pointer_activation_returns_one_action :: proc(t: ^testing.T) {
	rt := new_runtime(Rect{0, 0, 400, 300})
	defer destroy_runtime(&rt)
	_, opener := context_menu_test_build(&rt)
	if opener == 0 { testing.expect(t, false, "test workspace row should be retained"); return }
	_ = context_menu_open(&rt, Rect{120, 80, 0, 0}, opener)
	_, _ = context_menu_test_build(&rt)
	first := context_menu_test_find(&rt, "Rename", .Button)
	if first == 0 { testing.expect(t, false, "first menu action should be retained"); return }
	item := rt.nodes[first]
	x := item.bounds.x + item.bounds.w/2
	y := item.bounds.y + item.bounds.h/2
	_ = process_pointer(&rt, Pointer_Event{kind=.Down, x=x, y=y, button=POINTER_BUTTON_PRIMARY})
	_ = process_pointer(&rt, Pointer_Event{kind=.Up, x=x, y=y, button=POINTER_BUTTON_PRIMARY})
	action, _ := context_menu_test_build(&rt)
	testing.expect(t, action == Action_ID(11), "clicking an item should return its semantic action")
	testing.expect(t, !context_menu_is_open(&rt), "pointer activation should close the menu")
	testing.expect(t, rt.focused == opener, "pointer activation should restore the invoking focus owner")
	action, _ = context_menu_test_build(&rt)
	testing.expect(t, action == 0, "a menu action must be delivered only once")
}

@(test)
test_secondary_click_does_not_activate_or_focus_workspace_button :: proc(t: ^testing.T) {
	rt := new_runtime(Rect{0, 0, 400, 300})
	defer destroy_runtime(&rt)
	_, opener := context_menu_test_build(&rt)
	if opener == 0 { testing.expect(t, false, "test workspace row should be retained"); return }
	_ = process_pointer(&rt, Pointer_Event{kind=.Down, x=10, y=10, button=POINTER_BUTTON_SECONDARY})
	_ = process_pointer(&rt, Pointer_Event{kind=.Up, x=10, y=10, button=POINTER_BUTTON_SECONDARY})
	testing.expect(t, rt.activation_node == 0, "secondary-click should not activate an ordinary workspace button")
	testing.expect(t, rt.focused == 0, "secondary-click should leave ordinary keyboard focus unchanged")
}
