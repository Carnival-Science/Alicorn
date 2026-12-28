#+build !js

package sdl3_accessibility

import "core:strings"
import "core:testing"
import "core:c/libc"
import alicorn "alicorn:runtime"
import ak "accesskit:accesskit"

when ODIN_OS == .Windows || ODIN_OS == .Darwin || ODIN_OS == .Linux {
@(test)
test_native_accessibility_node_builder_returns_live_owned_node :: proc(t: ^testing.T) {
	node, ok := native_accessibility_build_node(
		Accessibility_Projection_Node{role = .Button, label = "Accessible action"},
		0,
	)
	testing.expect(t, ok && node.raw != nil,
		"the native builder must return a live owned AccessKit node")
	if !ok { return }
	defer ak.node_destroy(&node)

	label := ak.accesskit_node_label(node.raw)
	if label == nil {
		testing.expect(t, false, "the returned node must remain readable after the builder returns")
		return
	}
	defer ak.accesskit_string_free(label)
	testing.expect(t, libc.strcmp(label, cstring("Accessible action")) == 0,
		"the returned node must retain the expected label")
}

@(test)
test_native_accessibility_node_exports_scrolling_axes_only :: proc(t: ^testing.T) {
	node, ok := native_accessibility_build_node(
		Accessibility_Projection_Node{role=.Scroll_View, scroll={y=40, y_max=300, has_y=true}},
		0, 2, 2,
	)
	testing.expect(t, ok)
	if !ok { return }
	defer ak.node_destroy(&node)
	y, has_y := ak.node_scroll_y(&node)
	y_min, has_y_min := ak.node_scroll_y_min(&node)
	y_max, has_y_max := ak.node_scroll_y_max(&node)
	_, has_x := ak.node_scroll_x(&node)
	_, has_x_max := ak.node_scroll_x_max(&node)
	testing.expect(t, has_y && y == 80 && has_y_min && y_min == 0 && has_y_max && y_max == 600,
		"scroll values must use the same physical pixels as exported bounds")
	testing.expect(t, !has_x && !has_x_max, "an axis that cannot scroll must stay absent")
}

@(test)
test_native_accessibility_paging_follows_the_scrolling_axis :: proc(t: ^testing.T) {
	Case :: struct { scroll: alicorn.Semantic_Scroll, horizontal: bool }
	cases := [?]Case{
		{{x_max=300, has_x=true}, true},
		{{y_max=300, has_y=true}, false},
		{{x_max=300, has_x=true, y_max=300, has_y=true}, false},
		{{}, false}, // an application-owned collection without scroll geometry
	}
	for c in cases {
		source := Accessibility_Projection_Node{role=.Scroll_View, scroll=c.scroll, actions={.Scroll_Forward, .Scroll_Backward}}
		node, ok := native_accessibility_build_node(source, 0)
		testing.expect(t, ok)
		if !ok { continue }
		defer ak.node_destroy(&node)
		testing.expect_value(t, ak.node_supports_action(&node, ACCESSKIT_ACTION_SCROLL_RIGHT), c.horizontal)
		testing.expect_value(t, ak.node_supports_action(&node, ACCESSKIT_ACTION_SCROLL_LEFT), c.horizontal)
		testing.expect_value(t, ak.node_supports_action(&node, ACCESSKIT_ACTION_SCROLL_DOWN), !c.horizontal)
		testing.expect_value(t, ak.node_supports_action(&node, ACCESSKIT_ACTION_SCROLL_UP), !c.horizontal)
		right, _, right_ok := native_accessibility_action_to_semantic(ACCESSKIT_ACTION_SCROLL_RIGHT, source)
		left, _, left_ok := native_accessibility_action_to_semantic(ACCESSKIT_ACTION_SCROLL_LEFT, source)
		_, _, down_ok := native_accessibility_action_to_semantic(ACCESSKIT_ACTION_SCROLL_DOWN, source)
		testing.expect(t, right_ok == c.horizontal && left_ok == c.horizontal && down_ok == !c.horizontal,
			"only the advertised directions are accepted")
		if c.horizontal { testing.expect(t, right == .Scroll_Forward && left == .Scroll_Backward) }
	}
}
}
when ODIN_OS == .Windows || ODIN_OS == .Darwin || ODIN_OS == .Linux {
@(test)
test_native_accessibility_exported_bounds_include_host_inset :: proc(t: ^testing.T) {
	source := alicorn.Rect{4, 10, 80, 20}
	without_inset := native_accessibility_bounds(source, 0)
	with_inset := native_accessibility_bounds(source, 8)
	retina := native_accessibility_bounds(source, 8, 2, 2)
	testing.expect(t,
		without_inset.x0 == 4 && without_inset.y0 == 10 && without_inset.x1 == 84 && without_inset.y1 == 30 &&
		with_inset.x0 == 4 && with_inset.y0 == 18 && with_inset.x1 == 84 && with_inset.y1 == 38,
		"host inset must translate exported Y bounds while preserving horizontal position and dimensions")
	testing.expect(t,
		retina.x0 == 8 && retina.y0 == 36 && retina.x1 == 168 && retina.y1 == 76,
		"2x accessibility bounds must be physical pixels after applying the logical host inset")
}
}

@(test)
test_native_accessibility_sync_tracks_host_bounds_geometry :: proc(t: ^testing.T) {
	settled := native_accessibility_sync_plan(
		true, 12, 12,
		20, 20,
	)
	testing.expect(t, !settled.required && !settled.force_snapshot,
		"unchanged semantic and host geometry must stay idle")

	inset_changed := native_accessibility_sync_plan(
		true, 12, 12,
		20, 28,
	)
	testing.expect(t, inset_changed.required && inset_changed.force_snapshot,
		"a host inset change must refresh all exported bounds with a full snapshot")

	settled_after_update := native_accessibility_sync_plan(
		true, 12, 12,
		28, 28,
	)
	testing.expect(t, !settled_after_update.required,
		"once the changed geometry is observed, repeated syncs must return to true idle")
}

@(test)
test_native_accessibility_sync_distinguishes_incremental_and_host_geometry :: proc(t: ^testing.T) {
	semantic_change := native_accessibility_sync_plan(
		true, 12, 13,
		20, 20,
	)
	testing.expect(t, semantic_change.required && !semantic_change.force_snapshot,
		"a new semantic revision can use the existing incremental update path")

	semantic_and_geometry_change := native_accessibility_sync_plan(
		true, 12, 12,
		20, 28,
	)
	testing.expect(t, semantic_and_geometry_change.required && semantic_and_geometry_change.force_snapshot,
		"a host geometry change must force full bounds even with an unchanged semantic revision")

	semantic_change_with_host_current := native_accessibility_sync_plan(
		true, 12, 13,
		20, 20,
	)
	testing.expect(t, semantic_change_with_host_current.required && !semantic_change_with_host_current.force_snapshot,
		"semantic-only updates retain their incremental path regardless of adapter activation")
}

@(test)
test_native_accessibility_sync_refreshes_after_backing_scale_change :: proc(t: ^testing.T) {
	changed := native_accessibility_sync_plan(
		true, 12, 12,
		0, 0,
		1, 1, 2, 2,
	)
	settled := native_accessibility_sync_plan(
		true, 12, 12,
		0, 0,
		2, 2, 2, 2,
	)
	changed_y_only := native_accessibility_sync_plan(
		true, 12, 12,
		0, 0,
		2, 1, 2, 1.5,
	)
	testing.expect(t, changed.required && changed.force_snapshot,
		"backing-scale changes must refresh physical accessibility bounds without semantic changes")
	testing.expect(t, !settled.required && !settled.force_snapshot,
		"a stable backing scale must return to the idle path")
	testing.expect(t, changed_y_only.required && changed_y_only.force_snapshot,
		"per-axis backing-scale changes must be detected independently")
}

when ODIN_OS == .Windows || ODIN_OS == .Darwin {
@(private="file")
accesskit_debug :: proc(nodes: []Accessibility_Projection_Node, focus: u64, title := "") -> string {
	raw := native_accessibility_build_tree_update(nodes, focus, 1, 0, 1, 1, include_tree_info=true, window_title=title)
	defer ak.accesskit_tree_update_free(raw)
	text := ak.accesskit_tree_update_debug(raw)
	defer ak.accesskit_string_free(text)
	return strings.clone_from_cstring(text, context.temp_allocator)
}

// Two windows of one application must not sound alike.
@(test)
test_native_accessibility_window_is_named_by_its_title :: proc(t: ^testing.T) {
	nodes := [2]Accessibility_Projection_Node{{id=1, role=.Window, label="Alicorn"}, {id=2, role=.Button, label="Save"}}
	append(&nodes[0].children, 2)
	defer delete(nodes[0].children)
	exported := accesskit_debug(nodes[:], 2, "notes.txt")
	testing.expectf(t, strings.contains(exported, "notes.txt") && !strings.contains(exported, "label: \"Alicorn\"") &&
		strings.contains(exported, "Save"), "the title should name the window only: %s", exported)
	exported = accesskit_debug(nodes[:], 2)
	testing.expectf(t, strings.contains(exported, "Alicorn"), "a window without a title keeps a name: %s", exported)
}

@(test)
test_native_accessibility_text_field_exports_its_active_descendant :: proc(t: ^testing.T) {
	nodes := [3]Accessibility_Projection_Node{
		{id=1, role=.Window},
		{id=2, role=.Text_Input, label="Search", current_item_id=3},
		{id=3, role=.Button, label="First"},
	}
	append(&nodes[0].children, 2, 3)
	defer delete(nodes[0].children)
	exported := accesskit_debug(nodes[:], 2)
	testing.expectf(t, strings.contains(exported, "active_descendant: #3"), "missing from %s", exported)
	nodes[1].current_item_id = 0
	exported = accesskit_debug(nodes[:], 2)
	testing.expectf(t, !strings.contains(exported, "active_descendant"), "unexpected in %s", exported)
}
}
