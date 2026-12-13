package alicorn

// The default Text_Field editing menu (issue #297). It is an ordinary transient
// context menu that the Runtime describes, as it does for Select.
//
// The application goes first: the menu opens only for a secondary click or
// Context Menu key that no interaction scope claimed and the application did
// not answer by opening a menu of its own. A later context_menu_open always
// replaces it. text_field_context_menu_suppress turns it off for one field, and
// a generic text_input_target never gets it.
//
// Items run the same procedures as the keyboard shortcuts, during the input
// event that chose them, which browsers require for clipboard access.

TEXT_MENU_WIDTH :: f32(240)

Text_Menu_Command :: enum { Undo, Redo, Cut, Copy, Paste, Delete, Select_All }

// Which keys the menu names beside each item.
Text_Menu_Shortcuts :: enum u8 { Platform_Default, Apple, Control }

Text_Menu :: struct {
	owner: Node_ID, // zero unless the open context menu is this one
	items: [Text_Menu_Command]Node_ID,
	shortcuts: Text_Menu_Shortcuts,
}

// text_menu_set_shortcuts is for hosts that learn the platform at run time.
text_menu_set_shortcuts :: proc(rt: ^Runtime, shortcuts: Text_Menu_Shortcuts) {
	if rt != nil { rt.text_menu.shortcuts = shortcuts }
}

// text_menu_is_open reports whether the open context menu is the default one.
text_menu_is_open :: proc(rt: ^Runtime) -> bool {
	return rt != nil && rt.context_menu.open && rt.text_menu.owner != 0
}

// text_field_context_menu_suppress turns the default menu off for a field
// emitted in the current description.
text_field_context_menu_suppress :: proc(ui: ^UI, id: Node_ID) -> bool {
	if ui == nil || ui.runtime == nil || !ui.runtime.frame_open || id == 0 { return false }
	rt := ui.runtime
	for index := len(rt.pending)-1; index >= 0; index -= 1 {
		item := &rt.pending[index]
		if item.kind != .Description || item.description.id != id { continue }
		item.description.text_menu_suppressed = true
		return true
	}
	return false
}

@(private)
text_menu_target :: proc(rt: ^Runtime, id: Node_ID) -> (^Node, bool) {
	if rt == nil || id == 0 || rt.text_clipboard.on_change == nil { return nil, false }
	node, found := rt.nodes[id]
	if !found || !node_is_presentation_active(rt, id) || node.kind != .Text_Field ||
	   node.disabled || node.composition.active || node.text_menu_suppressed {
		return nil, false
	}
	return node, true
}

@(private)
text_menu_open_at :: proc(rt: ^Runtime, owner: Node_ID, anchor: Rect) -> bool {
	if rt.context_menu.open || !focus(rt, owner) { return false }
	if !context_menu_open(rt, anchor, owner, TEXT_MENU_WIDTH) { return false }
	rt.text_menu.owner = owner
	return true
}

// text_menu_offer_pointer opens the default menu for a secondary press on a
// field. Hosts call it after the application has seen the event.
text_menu_offer_pointer :: proc(rt: ^Runtime, event: Pointer_Event, target: Node_ID) -> bool {
	if rt == nil || event.kind != .Down || event.button != POINTER_BUTTON_SECONDARY ||
	   rt.context_menu.pointer_consumed {
		return false
	}
	node, ok := text_menu_target(rt, target)
	if !ok { return false }
	if _, claimed := interaction_scope_for_pointer(rt, event, target); claimed { return false }
	if rt.context_menu.open { return false }

	// A press inside the selection keeps it; anywhere else moves the caret.
	if node.text_run_valid {
		hit := text_field_hit_test(rt, target, event.x, event.y)
		start, end := text_field_selected_range(node)
		if start == end || hit.byte < start || hit.byte > end {
			_ = set_text_position(rt, target, hit)
		}
	}
	return text_menu_open_at(rt, target, Rect{event.x, event.y, 0, 0})
}

// text_menu_offer_key opens the default menu at the caret after a Context Menu
// key that nothing else handled.
text_menu_offer_key :: proc(rt: ^Runtime) -> bool {
	if rt == nil { return false }
	node, ok := text_menu_target(rt, rt.focused)
	if !ok { return false }
	anchor := layout_node_finalized_geometry(rt, node.id).bounds
	if caret := text_node_caret_geometry(rt, node.id, node.caret); caret.valid { anchor = caret.rect }
	return text_menu_open_at(rt, node.id, anchor)
}

@(private)
text_menu_enabled :: proc(rt: ^Runtime, node: ^Node, command: Text_Menu_Command) -> bool {
	start, end := text_field_selected_range(node)
	selected := start != end
	clipboard_state := &rt.text_clipboard
	writable := clipboard_state.native.set_text != nil || clipboard_state.service.write_text != nil
	readable := clipboard_state.native.get_text != nil || clipboard_state.service.read_text != nil
	switch command {
	case .Undo: return text_field_can_undo(rt, node.id)
	case .Redo: return text_field_can_redo(rt, node.id)
	case .Cut, .Copy: return selected && writable
	case .Paste: return readable
	case .Delete: return selected
	case .Select_All: return len(node.text) > 0
	}
	return false
}

@(private)
text_menu_labels :: proc(rt: ^Runtime, command: Text_Menu_Command) -> (label, shortcut: string) {
	apple := rt.text_menu.shortcuts == .Apple
	if rt.text_menu.shortcuts == .Platform_Default {
		when ODIN_OS == .Darwin { apple = true }
	}
	// Spelled out: the bundled fonts have no Command or Shift symbols.
	switch command {
	case .Undo: return "Undo", "Cmd+Z" if apple else "Ctrl+Z"
	case .Redo: return "Redo", "Shift+Cmd+Z" if apple else "Ctrl+Y"
	case .Cut: return "Cut", "Cmd+X" if apple else "Ctrl+X"
	case .Copy: return "Copy", "Cmd+C" if apple else "Ctrl+C"
	case .Paste: return "Paste", "Cmd+V" if apple else "Ctrl+V"
	case .Delete: return "Delete", ""
	case .Select_All: return "Select All", "Cmd+A" if apple else "Ctrl+A"
	}
	return "", ""
}

// text_menu_state_part draws one row-state wash across the row, shown by the
// owner's state through the retained visual-part mechanism.
TEXT_MENU_ROW_PADDING :: f32(7)

@(private)
text_menu_state_part :: proc(ui: ^UI, owner: Node_ID, key: u64, role: Style_Color_Role, alpha: f32, visibility: Visual_Part_Visibility, label: string) {
	wash := style_color(ui, role)
	wash.a = alpha
	// Placement is relative to the row's content box, which its padding insets, so
	// the wash starts at minus that padding and spans the whole row.
	rt := ui.runtime
	row_width := rt.context_menu.preferred_width - 2*rt.context_menu.padding
	part := surface_begin(ui, surface_core_color_role(.Subtle_Surface), key=key_u64(key+10),
		style=layout_style(width=row_width, height=rt.context_menu.item_height),
		shape=Surface_Shape{kind=.Rounded_Rectangle, corner_radius=4},
		fill=wash, label=label)
	if part == 0 { return }
	surface_end(ui)
	_ = position_child(ui, part, positioned(-TEXT_MENU_ROW_PADDING, -TEXT_MENU_ROW_PADDING))
	_ = visual_part_attach(ui, part, owner, visual_part_core(.Overlay), visibility)
}

@(private)
text_menu_item :: proc(ui: ^UI, node: ^Node, command: Text_Menu_Command) {
	rt := ui.runtime
	label, shortcut := text_menu_labels(rt, command)
	enabled := text_menu_enabled(rt, node, command)
	id, _ := button_begin(
		ui,
		label,
		key=key_pair(0x5445_5854_4D45_4E55, u64(command)+1),
		style=layout_style(.Row, height=rt.context_menu.item_height, padding=TEXT_MENU_ROW_PADDING, gap=12, align=.Center),
		state=Button_State{disabled=!enabled},
		variant=.Quiet,
		presentation=.Custom,
	)
	if id == 0 { return }
	context_menu_semantic_item(ui, id, label, enabled)
	rt.text_menu.items[command] = id
	keyboard_active := rt.focused == id
	if keyboard_active {
		pending := &rt.pending[len(rt.pending)-1]
		if pending.kind == .Description && pending.description.id == id { pending.description.selected = true }
	}
	// A Custom button paints nothing itself, so its state is drawn by overlay
	// parts that wear the field's theme, with the same colours the Quiet button
	// recipe gives ordinary menu and list rows: Accent_Hover for pointer and
	// keyboard feedback, and Accent_Pressed while pressed. A disabled row is
	// inert and gets none.
	if enabled {
		if keyboard_active { text_menu_state_part(ui, id, 1, .Accent_Hover, 0.34, .Always, "text menu active row") }
		text_menu_state_part(ui, id, 2, .Accent_Hover, 0.22, .Owner_Hovered, "text menu hover")
		text_menu_state_part(ui, id, 3, .Accent_Pressed, 0.58, .Owner_Pressed, "text menu pressed")
	}
	ink := style_color(ui, .Text if enabled else .Muted_Text)
	_ = text(ui, label, key=key_u64(1), style=layout_style(.Row, grow=1), color=ink)
	if shortcut != "" {
		_ = text(ui, shortcut, key=key_u64(2), color=style_color(ui, .Muted_Text))
	}
	button_end(ui)
	rt.context_menu.content_height += rt.context_menu.item_height
	rt.context_menu.item_index += 1
}

// text_menu_overlay_describe runs after the application's root and overlays.
@(private)
text_menu_overlay_describe :: proc(ui: ^UI) {
	rt := ui.runtime
	if !text_menu_is_open(rt) { return }
	node, ok := text_menu_target(rt, rt.text_menu.owner)
	if !ok || len(rt.stack) != 0 { return } // end_frame closes an undescribed menu

	// The menu wears the theme of the field it belongs to.
	previous := rt.style_environment
	defer rt.style_environment = previous
	if environment, found := overlay_owner_environment(rt, node.id); found { rt.style_environment = environment }
	if !context_menu_begin_in_environment(ui, key_pair(u64(node.id), 0x54455854), TEXT_MENU_WIDTH, CONTEXT_MENU_DEFAULT_ITEM_HEIGHT) { return }
	text_menu_item(ui, node, .Undo)
	text_menu_item(ui, node, .Redo)
	context_menu_separator(ui)
	text_menu_item(ui, node, .Cut)
	text_menu_item(ui, node, .Copy)
	text_menu_item(ui, node, .Paste)
	text_menu_item(ui, node, .Delete)
	context_menu_separator(ui)
	text_menu_item(ui, node, .Select_All)
	_ = context_menu_end(ui)
}

// text_menu_activate runs the item that input just activated, if it is one of
// the default menu's.
@(private)
text_menu_activate :: proc(rt: ^Runtime) {
	if !text_menu_is_open(rt) || rt.activation_node == 0 { return }
	owner := rt.text_menu.owner
	for id, command in rt.text_menu.items {
		if id != rt.activation_node { continue }
		rt.activation_node = 0
		context_menu_close_internal(rt, true) // returns focus to the field
		text_menu_run(rt, owner, command)
		return
	}
}

@(private)
text_menu_run :: proc(rt: ^Runtime, owner: Node_ID, command: Text_Menu_Command) {
	node, ok := text_menu_target(rt, owner)
	if !ok || rt.focused != owner { return }
	switch command {
	case .Undo: text_field_clipboard_deliver(rt, text_field_undo(rt, owner))
	case .Redo: text_field_clipboard_deliver(rt, text_field_redo(rt, owner))
	case .Cut: _ = text_field_cut(rt, owner)
	case .Copy: _ = text_field_copy(rt, owner)
	case .Paste: _ = text_field_paste(rt, owner)
	case .Delete:
		start, end := text_field_selected_range(node)
		if start != end {
			text_field_clipboard_deliver(rt, process_text_edit(rt, owner, Text_Edit{.Backspace, ""}))
		}
	case .Select_All: _ = set_text_selection(rt, owner, 0, len(node.text))
	}
}
