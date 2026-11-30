#+build !js
package alicorn

import "core:testing"

ISSUE248_EFFECT_TEST_ROOT :: Source_Site{"runtime/issue248_effects_test.odin", 10, 1, "issue248_effect_root"}
ISSUE248_EFFECT_TEST_SURFACE :: Source_Site{"runtime/issue248_effects_test.odin", 20, 1, "issue248_effect_surface"}
ISSUE248_EFFECT_TEST_TEXT :: Source_Site{"runtime/issue248_effects_test.odin", 30, 1, "issue248_effect_text"}

issue248_effect_test_stack :: proc(color_variant: bool = false, inset: f32 = 1) -> Issue248_Surface_Effect_Stack {
	highlight := Color{1, 1, 1, 0.055}
	if color_variant { highlight = Color{0.92, 0.57, 0.24, 0.14} }
	return Issue248_Surface_Effect_Stack{count=2, layers=[4]Issue248_Surface_Effect_Layer{
		{kind=.Inset_Fill, inset=inset, color=highlight},
		{kind=.Stroke, inset=inset, stroke_fill=Color{0.001, 0, 0, 0},
			stroke=Paint_Stroke{color=Color{0.72, 0.49, 0.24, 0.58}, width=1}, stroke_placement=.Inside},
		{}, {},
	}}
}

issue248_shadow_test_stack :: proc() -> Issue248_Surface_Effect_Stack {
	return Issue248_Surface_Effect_Stack{count=2, layers=[4]Issue248_Surface_Effect_Layer{
		{kind=.Outer_Shadow, color=Color{0.015, 0.025, 0.04, 0.5}, offset={3, 5}, softness=6, strength=0.72},
		{kind=.Inner_Shadow, color=Color{0.01, 0.015, 0.025, 0.42}, offset={-2, -1}, softness=4, strength=0.58},
		{}, {},
	}}
}

issue248_shadow_test_describe :: proc(rt: ^Runtime, stack: Issue248_Surface_Effect_Stack) -> Node_ID {
	invalidate_root(rt, "issue 248 independent shadow test")
	ui, build := begin_frame(rt)
	if !build { return 0 }
	container_begin_ex(&ui, .Root, ISSUE248_EFFECT_TEST_ROOT, key="issue248-shadow-root", explicit_key=true,
		style=layout_style(.Column, width=640, height=480))
	owner := surface_begin(&ui, surface_core_color_role(.Surface), key=key_u64(55),
		style=layout_style(.Column, width=220, height=64, clip=true),
		shape=surface_shape_rounded_corners(Surface_Corner_Radii{14, 8, 11, 5}),
		fill=Color{0.17, 0.2, 0.25, 1}, label="shadow owner")
	if owner != 0 { _ = issue248_surface_effect_stack_set(rt, owner, stack) }
	_ = text(&ui, "shadow content", key=key_string("issue248-shadow-content"),
		style=layout_style(.Row, height=20), color=Color{0.9, 0.92, 0.96, 1})
	surface_end(&ui)
	container_end(&ui)
	end_frame(&ui)
	return owner
}

issue248_effect_test_describe :: proc(
	rt: ^Runtime,
	width: f32 = 280,
	stack: Issue248_Surface_Effect_Stack = {},
	attach_effects: bool = false,
	include_surface: bool = true,
) -> Node_ID {
	invalidate_root(rt, "issue 248 retained effects test")
	ui, build := begin_frame(rt)
	if !build { return 0 }
	container_begin_ex(&ui, .Root, ISSUE248_EFFECT_TEST_ROOT, key="issue248-effect-root", explicit_key=true,
		style=layout_style(.Column, width=640, height=480))
	owner := Node_ID(0)
	if include_surface {
		owner = surface_begin(&ui, surface_core_color_role(.Surface), key=key_u64(1),
			style=layout_style(.Column, width=width, height=52, clip=true),
			shape=surface_shape_rounded_corners(Surface_Corner_Radii{top_left=7, top_right=11, bottom_right=5, bottom_left=3}),
			fill=Color{0.105, 0.135, 0.185, 1},
			stroke=Paint_Stroke{color=Color{0.24, 0.29, 0.37, 1}, width=1},
			stroke_placement=.Inside,
			label="issue 248 effect owner")
		if attach_effects && !issue248_surface_effect_stack_set(rt, owner, stack) {
			rt.diagnostic = "issue 248 effect stack declaration failed"
		}
		_ = text(&ui, "Retained surface", key=key_string("issue248-effect-caption"),
			style=layout_style(.Row, height=20), color=Color{0.82, 0.85, 0.9, 1})
		surface_end(&ui)
	}
	container_end(&ui)
	end_frame(&ui)
	return owner
}

issue248_effect_test_owned_commands :: proc(rt: ^Runtime, owner: Node_ID) -> int {
	count := 0
	for command in rt.display_target {
		if command.owner == owner { count += 1 }
	}
	return count
}

@(test)
test_issue248_retained_effects_are_sparse_and_stay_in_owner_paint :: proc(t: ^testing.T) {
	rt := new_runtime(Rect{0, 0, 640, 480})
	defer destroy_runtime(&rt)

	owner := issue248_effect_test_describe(&rt, stack=issue248_effect_test_stack(), attach_effects=true)
	owner_node, owner_found := rt.nodes[owner]
	text_node: ^Node
	for _, node in rt.nodes {
		if node != nil && node.kind == .Text { text_node = node; break }
	}
	state := issue248_surface_effect_state(&rt)
	testing.expect(t, owner_found && owner_node != nil && text_node != nil &&
		len(rt.nodes) == 3 && state != nil,
		"effect layers must be sparse paint products, not additional retained layout nodes")
	testing.expect(t, issue248_effect_test_owned_commands(&rt, owner) == 3,
		"the base and two effect layers should occupy one logical owner's retained display range")
	if owner_found && owner_node != nil && state != nil {
		layer_count := 0
		for command in owner_node.paint {
			if command.issue248_effect_layer_index == 0 { continue }
			layer_count += 1
			node, is_node := rt.nodes[command.owner]
			testing.expect(t, command.owner == owner && is_node && node == owner_node,
				"effect paint products should keep their actual retained surface owner")
		}
		testing.expect(t, layer_count == 2 &&
			presentation_output_node_in_root(&rt, owner, owner_node.parent),
			"effect commands should route with their logical owner to an independently presented root")
		testing.expect(t, drag_preview_owner_is_descendant(&rt, owner, owner_node.parent),
			"effect commands should follow their owner when its subtree is captured for drag preview")
	}
	if state != nil && owner_found && owner_node != nil && len(owner_node.paint) >= 3 {
		first_shape_ok := false
		second_shape_ok := false
		for command in owner_node.paint {
			if command.issue248_effect_layer_index == 0 { continue }
			shape, shape_ok := paint_command_surface_shape_resolve(&rt, command)
			if !shape_ok { continue }
			if command.issue248_effect_layer_index == 1 {
				first_shape_ok = shape.kind == .Rounded_Rectangle_Per_Corner &&
					shape.corner_radii == Surface_Corner_Radii{6, 10, 4, 2}
			} else if command.issue248_effect_layer_index == 2 {
				second_shape_ok = shape.kind == .Rounded_Rectangle_Per_Corner &&
					shape.corner_radii == Surface_Corner_Radii{6, 10, 4, 2}
			}
		}
		testing.expect(t, first_shape_ok && second_shape_ok,
			"per-corner shape data must resolve for each inset layer without growing Paint_Command")
	}
	if !owner_found || owner_node == nil || text_node == nil { return }

	before_frame := rt.stats
	before_effects := issue248_surface_effect_stats(&rt)
	testing.expect(t, before_effects.pending_descriptions_examined == 1,
		"declaring an effect immediately after a new owner should examine only the newest pending description")
	stack := issue248_effect_test_stack(color_variant=true)
	set_ok := issue248_surface_effect_stack_set(&rt, owner, stack)
	update_paint(&rt)
	after_effects := issue248_surface_effect_stats(&rt)
	testing.expect(t, set_ok && after_effects.geometry_cache_hits == before_effects.geometry_cache_hits+1 &&
		after_effects.geometry_lowerings == before_effects.geometry_lowerings,
		"changing only a layer color should reuse the owner's relative geometry")
	testing.expect(t, rt.stats.measure_nodes_examined == before_frame.measure_nodes_examined &&
		rt.stats.layout_nodes_visited == before_frame.layout_nodes_visited &&
		rt.stats.text_shape_requests == before_frame.text_shape_requests &&
		rt.stats.paint_nodes_visited == before_frame.paint_nodes_visited+1,
		"a layer color update should repaint one owner without layout, measurement, or text shaping")
	retained_text_node, retained_text_found := rt.nodes[text_node.id]
	testing.expect(t, retained_text_found && retained_text_node == text_node && retained_text_node.text == "Retained surface",
		"effect repaint should preserve the retained text child identity and value")
	testing.expect(t, issue248_effect_test_owned_commands(&rt, owner) == 3,
		"effect repaint should preserve the ordered paint range")

	before_frame = rt.stats
	before_effects = after_effects
	stack = issue248_effect_test_stack(color_variant=true, inset=2)
	set_ok = issue248_surface_effect_stack_set(&rt, owner, stack)
	update_paint(&rt)
	after_effects = issue248_surface_effect_stats(&rt)
	testing.expect(t, set_ok && after_effects.geometry_lowerings == before_effects.geometry_lowerings+1 &&
		after_effects.geometry_cache_hits == before_effects.geometry_cache_hits,
		"changing layer insets should lower only the affected owner's relative geometry")
	testing.expect(t, rt.stats.measure_nodes_examined == before_frame.measure_nodes_examined &&
		rt.stats.layout_nodes_visited == before_frame.layout_nodes_visited &&
		rt.stats.text_shape_requests == before_frame.text_shape_requests,
		"an effect inset change should not measure, lay out, or reshape text")
	testing.expect(t, rt.stats.paint_nodes_visited == before_frame.paint_nodes_visited+1,
		"an effect inset change should repaint only its surface owner")
	testing.expect(t, rt.stats.display_commands_finalized-before_frame.display_commands_finalized == 3,
		"an effect inset change should finalize only the owner's base and effect layers")

	before_effects = after_effects
	owner = issue248_effect_test_describe(&rt, width=304, stack=stack, attach_effects=true)
	after_effects = issue248_surface_effect_stats(&rt)
	testing.expect(t, after_effects.geometry_lowerings == before_effects.geometry_lowerings+1,
		"resizing the owner should lower relative effect geometry once")
	testing.expect(t, issue248_effect_test_owned_commands(&rt, owner) == 3,
		"resizing must preserve the base and effect command order")

	one_layer := stack
	one_layer.count = 1
	commands_before_remove_one := len(rt.display_target)
	removed_one := issue248_surface_effect_stack_set(&rt, owner, one_layer)
	update_paint(&rt)
	testing.expect(t, removed_one && issue248_effect_test_owned_commands(&rt, owner) == 2 &&
		len(rt.display_target) == commands_before_remove_one-1,
		"removing one layer should splice only that layer's retained command")

	commands_before_remove_all := len(rt.display_target)
	removed := issue248_surface_effect_stack_set(&rt, owner, {})
	update_paint(&rt)
	state = issue248_surface_effect_state(&rt)
	_, effect_entry_remains := state.entries[owner]
	testing.expect(t, removed && issue248_effect_test_owned_commands(&rt, owner) == 1 && !effect_entry_remains &&
		len(rt.display_target) == commands_before_remove_all-1,
		"removing effects should splice only their commands from the retained owner range")
}

@(test)
test_issue248_shadows_preserve_owner_bounds_and_painter_order :: proc(t: ^testing.T) {
	rt := new_runtime(Rect{0, 0, 640, 480})
	defer destroy_runtime(&rt)
	owner := issue248_shadow_test_describe(&rt, issue248_shadow_test_stack())
	owner_node, found := rt.nodes[owner]
	if !found || owner_node == nil {
		testing.expect(t, false, "shadow fixture should retain its original surface owner")
		return
	}
	outer_index, base_index, inner_index := -1, -1, -1
	for command, index in owner_node.paint {
		if command.issue248_effect_layer_index == 1 { outer_index = index }
		else if command.issue248_effect_layer_index == 2 { inner_index = index }
		else { base_index = index }
	}
	outer_layer, outer_geometry, outer_ok := issue248_surface_effect_layer_resolve(&rt, owner, 1)
	inner_layer, inner_geometry, inner_ok := issue248_surface_effect_layer_resolve(&rt, owner, 2)
	outer_command := owner_node.paint[outer_index] if outer_index >= 0 else Paint_Command{}
	base_command := owner_node.paint[base_index] if base_index >= 0 else Paint_Command{}
	inner_command := owner_node.paint[inner_index] if inner_index >= 0 else Paint_Command{}
	text_after_owner := false
	for command in rt.display_target {
		if command.owner == owner { continue }
		if _, text_command := command.payload.(Text_Paint); text_command { text_after_owner = true; break }
	}
	base_bounds_match := base_command.bounds == owner_node.bounds
	outer_expands := outer_command.bounds.x < base_command.bounds.x && outer_command.bounds.y < base_command.bounds.y &&
		outer_command.bounds.x+outer_command.bounds.w > base_command.bounds.x+base_command.bounds.w &&
		outer_command.bounds.y+outer_command.bounds.h > base_command.bounds.y+base_command.bounds.h
	outer_uses_ancestor_clip := outer_command.clip == base_command.clip
	inner_stays_on_owner := inner_command.bounds == base_command.bounds
	testing.expect(t, outer_ok && inner_ok && outer_layer.kind == .Outer_Shadow && inner_layer.kind == .Inner_Shadow &&
		outer_index >= 0 && base_index >= 0 && inner_index >= 0 && outer_index < base_index && base_index < inner_index &&
		outer_expands && outer_uses_ancestor_clip && inner_stays_on_owner && base_bounds_match &&
		outer_geometry.source_bounds.w == base_command.bounds.w && inner_geometry.source_bounds == Rect{0, 0, base_command.bounds.w, base_command.bounds.h},
		"outer paint should extend beyond the owner while inner paint stays over its surface in painter order")
	testing.expect(t, owner_node.bounds == base_command.bounds && text_after_owner && len(rt.nodes) == 3,
		"shadow visuals must not extend layout, hit target, accessibility, or retained-node geometry")

	// Removing the leading outer command exercises a different splice boundary
	// than removing post-surface decoration: the real surface command must stay
	// at the front of its retained owner range.
	outer_only := issue248_shadow_test_stack()
	outer_only.count = 1
	removed_inner := issue248_surface_effect_stack_set(&rt, owner, outer_only)
	update_paint(&rt)
	owner_node, found = rt.nodes[owner]
	remaining_is_outer_then_surface := found && owner_node != nil && len(owner_node.paint) == 2 &&
		owner_node.paint[0].issue248_effect_layer_index == 1 &&
		owner_node.paint[1].issue248_effect_layer_index == 0
	removed_outer := issue248_surface_effect_stack_set(&rt, owner, {})
	update_paint(&rt)
	owner_node, found = rt.nodes[owner]
	base_survives_shadow_removal := found && owner_node != nil && len(owner_node.paint) == 1 &&
		owner_node.paint[0].issue248_effect_layer_index == 0
	testing.expect(t, removed_inner && remaining_is_outer_then_surface && removed_outer && base_survives_shadow_removal,
		"removing leading outer-shadow paint must preserve the surface and correctly retire the sparse range")
}

@(test)
test_issue248_static_shadows_settle_to_idle :: proc(t: ^testing.T) {
	rt := new_runtime(Rect{0, 0, 640, 480})
	defer destroy_runtime(&rt)
	owner := issue248_shadow_test_describe(&rt, issue248_shadow_test_stack())
	if owner == 0 { testing.expect(t, false, "static shadow fixture should be described"); return }
	before := rt.stats
	allocations_before := rt.allocation_stats^
	for _ in 0..<100 {
		ui, build := begin_frame(&rt)
		if build { end_frame(&ui) }
	}
	testing.expect(t, rt.stats.frames_built == before.frames_built &&
		rt.stats.stage_visits == before.stage_visits &&
		rt.stats.measure_nodes_examined == before.measure_nodes_examined &&
		rt.stats.layout_nodes_visited == before.layout_nodes_visited &&
		rt.stats.paint_nodes_visited == before.paint_nodes_visited &&
		rt.stats.display_commands_finalized == before.display_commands_finalized &&
		rt.allocation_stats^ == allocations_before && !rt.invalidated,
		"static retained shadows must not schedule recurring description, layout, paint, or allocation work")
}

@(test)
test_issue248_shadow_inputs_are_bounded_and_geometry_is_reused :: proc(t: ^testing.T) {
	rt := new_runtime(Rect{0, 0, 640, 480})
	defer destroy_runtime(&rt)
	stack := issue248_shadow_test_stack()
	owner := issue248_shadow_test_describe(&rt, stack)
	if owner == 0 { testing.expect(t, false, "shadow fixture should be described"); return }
	state := issue248_surface_effect_state(&rt)
	before := state.stats
	stack.layers[0].color = Color{0.25, 0.05, 0.03, 0.38}
	stack.layers[0].strength = 0.5
	valid_color := issue248_surface_effect_stack_set(&rt, owner, stack)
	update_paint(&rt)
	color_stats := state.stats
	stack.layers[0].offset[0] += 1
	valid_offset := issue248_surface_effect_stack_set(&rt, owner, stack)
	update_paint(&rt)
	geometry_stats := state.stats
	invalid := stack
	invalid.layers[0].softness = ISSUE248_SURFACE_SHADOW_SOFTNESS_MAX+1
	invalid_softness := issue248_surface_effect_stack_is_valid(invalid)
	invalid.layers[0].softness = 4
	invalid.layers[0].offset[1] = ISSUE248_SURFACE_SHADOW_OFFSET_MAX+1
	invalid_offset := issue248_surface_effect_stack_is_valid(invalid)
	testing.expect(t, valid_color && color_stats.geometry_cache_hits == before.geometry_cache_hits+1 &&
		valid_offset && geometry_stats.geometry_lowerings == color_stats.geometry_lowerings+1 &&
		!invalid_softness && !invalid_offset,
		"shadow color changes should reuse cached geometry while bounded offset/softness changes relower it")
}

@(test)
test_issue248_accessibility_preferences_remove_translucent_shadow_layers :: proc(t: ^testing.T) {
	preference_cases := [2]Accessibility_Appearance_Preferences{
		{increased_contrast=true}, {reduce_transparency=true},
	}
	for preferences in preference_cases {
		rt := new_runtime(Rect{0, 0, 640, 480})
		observation := Accessibility_Appearance_Observation{
			preferences=preferences,
			known={.Increased_Contrast, .Reduce_Transparency},
		}
		_ = style_root_accessibility_observation_set(&rt, observation)
		owner := issue248_shadow_test_describe(&rt, issue248_shadow_test_stack())
		node, found := rt.nodes[owner]
		shadow_commands := 0
		if found && node != nil {
			for command in node.paint {
				if command.issue248_effect_layer_index == 1 || command.issue248_effect_layer_index == 2 { shadow_commands += 1 }
			}
		}
		testing.expect(t, found && node != nil && shadow_commands == 0 && len(node.paint) == 1 &&
			node.bounds.w == 220 && node.bounds.h == 64,
			"contrast and reduced-transparency modes should suppress decorative translucent shadows without changing the surface")
		destroy_runtime(&rt)
	}
}

@(test)
test_issue248_initial_owner_lookup_scales_with_immediate_declarations :: proc(t: ^testing.T) {
	rt := new_runtime(Rect{0, 0, 1280, 900})
	defer destroy_runtime(&rt)
	OWNER_COUNT :: 128

	ui, build := begin_frame(&rt)
	if !build {
		testing.expect(t, false, "initial effect-owner fixture should begin its frame")
		return
	}
	container_begin(&ui, .Root, key=key_string("issue248-many-owner-root"),
		style=layout_style(.Column, width=-1, height=-1))
	stack := issue248_effect_test_stack()
	all_declarations_succeeded := true
	for index in 0..<OWNER_COUNT {
		owner := surface_begin(&ui, surface_core_color_role(.Surface),
			key=key_u64(u64(index+1)),
			style=layout_style(.Column, width=240, height=40),
			fill=Color{0.1, 0.1, 0.1, 1})
		if owner == 0 || !issue248_surface_effect_stack_set(&rt, owner, stack) {
			all_declarations_succeeded = false
		}
		surface_end(&ui)
	}
	container_end(&ui)
	end_frame(&ui)

	state := issue248_surface_effect_state(&rt)
	testing.expect(t, all_declarations_succeeded && state != nil && len(state.entries) == OWNER_COUNT,
		"every immediately declared owner should retain its sparse effect descriptor")
	if state != nil {
		testing.expect(t, state.stats.pending_descriptions_examined == OWNER_COUNT,
			"initial construction should examine one pending description per owner, not rescan earlier descriptions")
	}
}

@(test)
test_issue248_new_owner_must_declare_effects_before_children :: proc(t: ^testing.T) {
	rt := new_runtime(Rect{0, 0, 640, 480})
	defer destroy_runtime(&rt)
	ui, build := begin_frame(&rt)
	if !build {
		testing.expect(t, false, "late declaration fixture should begin its frame")
		return
	}
	container_begin(&ui, .Root, key=key_string("issue248-late-owner-root"),
		style=layout_style(.Column, width=-1, height=-1))
	owner := surface_begin(&ui, surface_core_color_role(.Surface), key=key_u64(1),
		style=layout_style(.Column, width=240, height=48), fill=Color{0.1, 0.1, 0.1, 1})
	child := surface_begin(&ui, surface_core_color_role(.Surface), key=key_u64(2),
		style=layout_style(.Column, width=120, height=24), fill=Color{0.2, 0.2, 0.2, 1})
	accepted := issue248_surface_effect_stack_set(&rt, owner, issue248_effect_test_stack())
	testing.expect(t, owner != 0 && child != 0 && !accepted && rt.issue248_surface_effects == nil,
		"a newly described owner must declare its effects before describing children, without allocating sidecar state on rejection")
	surface_end(&ui)
	surface_end(&ui)
	container_end(&ui)
	end_frame(&ui)
}

@(test)
test_issue248_flat_surface_allocates_no_effect_sidecar :: proc(t: ^testing.T) {
	rt := new_runtime(Rect{0, 0, 640, 480})
	defer destroy_runtime(&rt)
	_ = issue248_effect_test_describe(&rt)
	testing.expect(t, rt.issue248_surface_effects == nil,
		"ordinary flat surfaces should not allocate the optional effect sidecar")
}

@(test)
test_issue248_retiring_effect_owner_releases_sparse_descriptors :: proc(t: ^testing.T) {
	rt := new_runtime(Rect{0, 0, 640, 480})
	defer destroy_runtime(&rt)
	owner := issue248_effect_test_describe(&rt, stack=issue248_effect_test_stack(), attach_effects=true)
	state := issue248_surface_effect_state(&rt)
	if owner == 0 || state == nil || len(state.entries) != 1 {
		testing.expect(t, false, "effect fixture should retain its sparse owner descriptor")
		return
	}
	_ = issue248_effect_test_describe(&rt, include_surface=false)
	testing.expect(t, len(state.entries) == 0,
		"retiring the owner should release its sparse effect descriptor")
}
