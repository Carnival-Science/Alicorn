#+build !js
package alicorn

import "core:testing"

@(private="file")
Tree :: struct {
	outer, a, b:       u64,
	a_runs, b_runs:    int,
	clicks:            int,
	button, outer_id, a_id: Node_ID,
}

// describe lays out outer{a{button}, b{text}}, three regions.
@(private="file")
describe :: proc(rt: ^Runtime, tree: ^Tree) {
	ui, build := begin_frame(rt)
	if !build { return }
	container_begin(&ui, .Root, key=key_string("root"), style=layout_style(.Column))
	outer, outer_reused := region_begin(&ui, "outer", tree.outer)
	tree.outer_id = outer
	if outer != 0 && !outer_reused {
		a, a_reused := region_begin(&ui, "a", tree.a)
		tree.a_id = a
		if a != 0 && !a_reused {
			tree.a_runs += 1
			id, clicked := button_ex(&ui, "Act", key="act", explicit_key=true)
			tree.button = id
			if clicked { tree.clicks += 1 }
		}
		region_end(&ui, a, a_reused, 0)
		b, b_reused := region_begin(&ui, "b", tree.b)
		if b != 0 && !b_reused { tree.b_runs += 1; _ = text(&ui, "b", key=key_string("text")) }
		region_end(&ui, b, b_reused, 0)
	}
	region_end(&ui, outer, outer_reused, 0)
	container_end(&ui)
	end_frame(&ui)
}

@(private="file")
press :: proc(rt: ^Runtime, id: Node_ID) -> bool {
	return focus(rt, id) && activate_focused(rt, .Enter)
}

@(test)
test_region_input_describes_only_the_path_to_the_control :: proc(t: ^testing.T) {
	rt := new_runtime(Rect{0, 0, 300, 200})
	defer destroy_runtime(&rt)
	tree := Tree{outer=1, a=1, b=1}
	describe(&rt, &tree)
	testing.expect(t, press(&rt, tree.button), "the button takes the key")
	describe(&rt, &tree)
	testing.expect_value(t, tree.clicks, 1)
	testing.expect_value(t, tree.a_runs, 2)
	testing.expect_value(t, tree.b_runs, 1)
	// The input is spent: the next description reuses the whole tree, and an idle
	// window describes nothing.
	invalidate_window(&rt, "unrelated")
	skipped := rt.stats.regions_skipped
	describe(&rt, &tree)
	testing.expect_value(t, rt.stats.regions_skipped, skipped+1)
	testing.expect_value(t, tree.a_runs, 2)
	built := rt.stats.frames_built
	describe(&rt, &tree)
	testing.expect_value(t, rt.stats.frames_built, built)
}

// Delivering input neither lowers the retained revision nor accepts a lower one.
@(test)
test_region_input_keeps_the_revision_high_water_mark :: proc(t: ^testing.T) {
	rt := new_runtime(Rect{0, 0, 300, 200})
	defer destroy_runtime(&rt)
	tree := Tree{outer=1, a=5, b=1}
	describe(&rt, &tree)
	tree.a = 3
	testing.expect(t, press(&rt, tree.button), "the button takes the key")
	describe(&rt, &tree)
	testing.expect_value(t, tree.clicks, 1)
	testing.expect(t, len(rt.diagnostic) > 0, "a lower revision is still reported")
	testing.expect_value(t, rt.nodes[tree.a_id].region_revision, 5)
	tree.a = 5
	invalidate_region(&rt, "outer", 1)
	describe(&rt, &tree)
	testing.expect_value(t, tree.a_runs, 2)
}

@(private="file")
scope_tree :: proc(rt: ^Runtime, inner, drop_last: bool) -> (first, second: Node_ID) {
	ui, _ := begin_frame(rt)
	container_begin(&ui, .Root, key=key_string("root"), style=layout_style(.Column))
	region, reused := region_begin(&ui, "scoped", 1)
	if region != 0 && !reused {
		first, _ = button_ex(&ui, "first", key="first", explicit_key=true)
		if inner { _ = interaction_scope_register(rt, first, nil, {keys={.Left}, modal=true}) }
	}
	region_end(&ui, region, reused, 0)
	second, _ = button_ex(&ui, "second", key="second", explicit_key=true)
	if !drop_last { _ = interaction_scope_register(rt, second, nil, {keys={.Left}, modal=true}) }
	container_end(&ui)
	end_frame(&ui)
	return
}

@(test)
test_reused_region_keeps_its_scope_and_its_place :: proc(t: ^testing.T) {
	rt := new_runtime(Rect{0, 0, 300, 200})
	defer destroy_runtime(&rt)
	first, second := scope_tree(&rt, true, false)
	for _ in 0..<2 {
		invalidate_window(&rt, "unrelated")
		_, _ = scope_tree(&rt, true, false)
		if !testing.expect_value(t, len(rt.interaction_scopes), 2) { return }
		testing.expect_value(t, rt.interaction_scopes[0].owner, first)
		testing.expect_value(t, rt.interaction_scopes[1].owner, second)
	}
	// A described owner that stops registering loses its scope, as before.
	invalidate_window(&rt, "scope closed")
	_, _ = scope_tree(&rt, true, true)
	testing.expect_value(t, len(rt.interaction_scopes), 1)
	// So does an owner in a region that was described again.
	invalidate_region(&rt, "scoped", 1)
	_, _ = scope_tree(&rt, false, true)
	testing.expect_value(t, len(rt.interaction_scopes), 0)
}
