#+build !js
package alicorn

import "core:testing"

@(private="file")
Overlay :: struct {
	key: string,
	// controls are button keys; one starting with "-" is disabled.
	controls: []string,
	initial: []string,
	in_group: bool,
}

@(private="file")
Scene :: struct {
	hide_opener, disable_opener, menu: bool,
	overlays: []Overlay,
}

@(private="file")
describe :: proc(rt: ^Runtime, scene: Scene) {
	invalidate_root(rt, "modal focus test")
	ui, _ := begin_frame(rt)
	container_begin_simple(&ui, .Root, key=key_string("root"), style=layout_style(.Column))
	button(&ui, "first", key=key_string("first"), style=layout_style())
	container_begin_simple(&ui, .Container, key=key_string("group"), style=layout_style(.Column), focusable=true)
	if !scene.hide_opener {
		button(&ui, "opener", key=key_string("opener"), style=layout_style(), state=Button_State{disabled=scene.disable_opener})
	}
	container_end(&ui)
	_ = text_field(&ui, "field", key=key_string("field"), style=layout_style(height=32))
	container_end(&ui)
	for overlay in scene.overlays {
		modal_overlay_begin(&ui, key_string(overlay.key), style=layout_style(.Column))
		group: Node_ID
		if overlay.in_group {
			group = container_begin_simple(&ui, .Container, key=key_string("body"), style=layout_style(.Column))
		}
		for name in overlay.controls {
			_ = button(&ui, name, key=key_string(name), style=layout_style(), state=Button_State{disabled=name[0] == '-'})
			for wanted in overlay.initial {
				if wanted == name { _ = modal_initial_focus(&ui, current_node_last_child(&ui)) }
			}
		}
		if overlay.in_group {
			container_end(&ui)
			_ = modal_initial_focus(&ui, group)
		}
		modal_overlay_end(&ui)
	}
	if scene.menu && context_menu_begin(&ui, key_string("menu")) {
		context_menu_item(&ui, 1, "Delete")
		_ = context_menu_end(&ui)
	}
	end_frame(&ui)
}

@(private="file")
expect_focus :: proc(t: ^testing.T, rt: ^Runtime, label: string, loc := #caller_location) {
	got := "nothing"
	if node, found := rt.nodes[rt.focused]; found { got = node.label if node.kind != .Text_Field else "field" }
	testing.expectf(t, got == label, "expected focus on %q, got %q", label, got, loc=loc)
}

@(private="file")
focus_label :: proc(t: ^testing.T, rt: ^Runtime, label: string, loc := #caller_location) {
	id := modal_overlay_test_node(rt, label)
	if label == "field" { id, _ = node_by_key(rt, key_string("field"), .Text_Field) }
	testing.expectf(t, focus(rt, id), "%q should accept focus", label, loc=loc)
}

@(private="file")
open_runtime :: proc() -> Runtime { return new_runtime(Rect{0, 0, 640, 480}) }

@(test)
test_modal_focus_moves_in_and_returns_in_the_same_description :: proc(t: ^testing.T) {
	rt := open_runtime()
	defer destroy_runtime(&rt)
	describe(&rt, {})
	focus_label(t, &rt, "opener")
	dialog := []Overlay{{key="dialog", controls={"cancel", "confirm"}, initial={"confirm"}}}
	describe(&rt, {overlays=dialog})
	expect_focus(t, &rt, "confirm")
	testing.expect(t, rt.invalidated, "a description that reads focus needs one more pass")
	describe(&rt, {overlays=dialog})
	testing.expect(t, !rt.invalidated, "a placed initial focus should settle")
	describe(&rt, {})
	expect_focus(t, &rt, "opener")
	testing.expect(t, len(rt.modal_focus) == 0, "closing should release the entry")
	describe(&rt, {})
	testing.expect(t, !rt.invalidated, "a restored focus should settle")
}

@(test)
test_modal_focus_defaults_to_the_first_control :: proc(t: ^testing.T) {
	rt := open_runtime()
	defer destroy_runtime(&rt)
	describe(&rt, {})
	describe(&rt, {overlays={{key="dialog", controls={"-off", "cancel", "confirm"}}}})
	expect_focus(t, &rt, "cancel")
}

@(test)
test_modal_initial_focus_skips_disabled_and_enters_groups :: proc(t: ^testing.T) {
	rt := open_runtime()
	defer destroy_runtime(&rt)
	describe(&rt, {})
	describe(&rt, {overlays={{key="a", controls={"one", "-two", "three"}, initial={"-two", "three"}}}})
	expect_focus(t, &rt, "three")
	describe(&rt, {})
	describe(&rt, {overlays={{key="b", controls={"-x", "y"}, in_group=true}}})
	expect_focus(t, &rt, "y")
}

@(test)
test_modal_initial_focus_acts_only_while_opening :: proc(t: ^testing.T) {
	rt := open_runtime()
	defer destroy_runtime(&rt)
	describe(&rt, {})
	dialog := []Overlay{{key="dialog", controls={"cancel", "confirm"}, initial={"confirm"}}}
	describe(&rt, {overlays=dialog})
	testing.expect(t, focus_traverse(&rt, .Next) != 0, "Tab should move inside the dialog")
	expect_focus(t, &rt, "cancel")
	describe(&rt, {overlays=dialog})
	expect_focus(t, &rt, "cancel")
}

@(test)
test_modal_initial_focus_reaches_a_control_from_a_corrective_description :: proc(t: ^testing.T) {
	rt := open_runtime()
	defer destroy_runtime(&rt)
	describe(&rt, {})
	describe(&rt, {overlays={{key="dialog", controls={"cancel"}, initial={"late"}}}})
	expect_focus(t, &rt, "cancel")
	describe(&rt, {overlays={{key="dialog", controls={"cancel", "late"}, initial={"late"}}}})
	expect_focus(t, &rt, "late")

	// Once the opening has settled, new content leaves focus alone.
	describe(&rt, {})
	describe(&rt, {overlays={{key="dialog", controls={"cancel"}, initial={"late"}}}})
	describe(&rt, {overlays={{key="dialog", controls={"cancel"}, initial={"late"}}}})
	testing.expect(t, !rt.invalidated, "the opening should have settled")
	describe(&rt, {overlays={{key="dialog", controls={"cancel", "late"}, initial={"late"}}}})
	expect_focus(t, &rt, "cancel")
}

@(test)
test_modal_focus_returns_through_nested_overlays :: proc(t: ^testing.T) {
	rt := open_runtime()
	defer destroy_runtime(&rt)
	describe(&rt, {})
	focus_label(t, &rt, "opener")
	outer := Overlay{key="outer", controls={"close", "more"}}
	inner := Overlay{key="inner", controls={"ok"}}
	describe(&rt, {overlays={outer}})
	focus_label(t, &rt, "more")
	describe(&rt, {overlays={outer, inner}})
	expect_focus(t, &rt, "ok")
	describe(&rt, {overlays={outer}})
	expect_focus(t, &rt, "more")
	describe(&rt, {})
	expect_focus(t, &rt, "opener")

	// Both at once.
	describe(&rt, {overlays={outer}})
	describe(&rt, {overlays={outer, inner}})
	describe(&rt, {})
	expect_focus(t, &rt, "opener")

	// The outer one first: the inner one keeps focus, then returns past it.
	describe(&rt, {overlays={outer}})
	describe(&rt, {overlays={outer, inner}})
	describe(&rt, {overlays={inner}})
	expect_focus(t, &rt, "ok")
	describe(&rt, {})
	expect_focus(t, &rt, "opener")
}

@(test)
test_modal_focus_overlay_opened_underneath_places_focus_when_uncovered :: proc(t: ^testing.T) {
	rt := open_runtime()
	defer destroy_runtime(&rt)
	describe(&rt, {})
	focus_label(t, &rt, "opener")
	lower := Overlay{key="lower", controls={"a", "b"}, initial={"b"}}
	upper := Overlay{key="upper", controls={"c"}}
	describe(&rt, {overlays={lower, upper}})
	expect_focus(t, &rt, "c")
	describe(&rt, {overlays={lower}})
	expect_focus(t, &rt, "b")
	describe(&rt, {})
	expect_focus(t, &rt, "opener")
}

@(test)
test_modal_focus_replacement_keeps_the_original_opener :: proc(t: ^testing.T) {
	rt := open_runtime()
	defer destroy_runtime(&rt)
	describe(&rt, {})
	focus_label(t, &rt, "opener")
	describe(&rt, {overlays={{key="palette", controls={"query"}}}})
	describe(&rt, {overlays={{key="quick-open", controls={"find"}}}})
	expect_focus(t, &rt, "find")
	describe(&rt, {})
	expect_focus(t, &rt, "opener")
}

@(test)
test_modal_focus_falls_back_near_a_missing_opener :: proc(t: ^testing.T) {
	dialog := []Overlay{{key="dialog", controls={"ok"}}}
	for scene in ([]Scene{{hide_opener=true}, {disable_opener=true}}) {
		rt := open_runtime()
		defer destroy_runtime(&rt)
		describe(&rt, {})
		focus_label(t, &rt, "opener")
		describe(&rt, {overlays=dialog})
		// Gone or disabled while the dialog is still open, then closed.
		during := scene
		during.overlays = dialog
		describe(&rt, during)
		describe(&rt, scene)
		group, found := node_by_key(&rt, key_string("group"), .Container)
		testing.expect(t, found && rt.focused == group, "focus should reach the opener's nearest focusable ancestor")
	}
}

@(test)
test_modal_focus_yields_to_an_explicit_request_after_closing :: proc(t: ^testing.T) {
	rt := open_runtime()
	defer destroy_runtime(&rt)
	describe(&rt, {})
	focus_label(t, &rt, "opener")
	describe(&rt, {overlays={{key="dialog", controls={"ok"}}}})
	focus_field :: proc(data: rawptr, rt: ^Runtime) {
		id, _ := node_by_key(rt, key_string("field"), .Text_Field)
		_ = focus(rt, id)
	}
	_ = interaction_after_frame_register(&rt, nil, focus_field)
	describe(&rt, {})
	expect_focus(t, &rt, "field")
	describe(&rt, {})
	expect_focus(t, &rt, "field")
}

@(test)
test_modal_focus_from_a_menu_returns_to_the_menus_owner :: proc(t: ^testing.T) {
	rt := open_runtime()
	defer destroy_runtime(&rt)
	describe(&rt, {})
	focus_label(t, &rt, "opener")
	testing.expect(t, context_menu_open_for_focused(&rt), "the menu should open")
	describe(&rt, {menu=true})
	expect_focus(t, &rt, "Delete")
	// The menu is not described again, so it closes as the dialog opens.
	describe(&rt, {overlays={{key="dialog", controls={"ok"}}}})
	expect_focus(t, &rt, "ok")
	describe(&rt, {})
	expect_focus(t, &rt, "opener")
}

@(test)
test_modal_focus_cancels_composition_and_publishes_focus :: proc(t: ^testing.T) {
	rt := open_runtime()
	defer destroy_runtime(&rt)
	describe(&rt, {})
	field, _ := node_by_key(&rt, key_string("field"), .Text_Field)
	testing.expect(t, focus(&rt, field), "the field should accept focus")
	testing.expect(t, process_text_editing(&rt, field, "ni", 0, 2), "composition should start")
	describe(&rt, {overlays={{key="dialog", controls={"cancel", "ok"}, initial={"ok"}}}})
	testing.expect(t, !rt.nodes[field].composition.active, "a covered field should not keep a composition")
	testing.expect(t, rt.semantic_keyboard_focus == semantic_visual_id(rt.focused), "accessibility should publish the new focus in the same frame")
	describe(&rt, {})
	testing.expect(t, rt.focused == field && rt.semantic_keyboard_focus == rt.nodes[field].semantic_id,
		"closing should publish the field again")
}

@(test)
test_modal_focus_is_local_to_its_window :: proc(t: ^testing.T) {
	left, right := open_runtime(), open_runtime()
	defer destroy_runtime(&left)
	defer destroy_runtime(&right)
	describe(&left, {})
	describe(&right, {})
	focus_label(t, &left, "opener")
	focus_label(t, &right, "field")
	dialog := []Overlay{{key="dialog", controls={"ok"}}}
	describe(&left, {overlays=dialog})
	expect_focus(t, &right, "field")
	describe(&right, {overlays=dialog})
	describe(&left, {})
	expect_focus(t, &left, "opener")
	expect_focus(t, &right, "ok")
	describe(&right, {})
	expect_focus(t, &right, "field")
}
