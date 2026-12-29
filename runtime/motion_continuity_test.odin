#+build !js
package alicorn

import "core:testing"

// Issue #143 conformance for opt-in layout continuity.

Continuity_Fixture :: struct {
	order: []u64,
	declare: bool,
	reduce_motion: bool,
	selected_width: u64,
	width: f32,
	direction: Writing_Direction,
	header_height: f32,
}

CONTINUITY_ITEM_WIDTH :: f32(40)
CONTINUITY_STEP :: CONTINUITY_ITEM_WIDTH+4

continuity_test_build :: proc(rt: ^Runtime, fixture: Continuity_Fixture) -> (strip: Node_ID, items: map[u64]Node_ID) {
	items = make(map[u64]Node_ID, allocator=context.temp_allocator)
	invalidate_root(rt, "continuity fixture update")
	ui, ready := begin_frame(rt)
	if !ready { return }
	container_begin_simple(&ui, .Root, key="continuity-root",
		style=layout_style(.Column, width=300, height=200, writing_direction=fixture.direction))
	scope := Style_Environment_Scope{}
	if fixture.reduce_motion {
		scope = style_environment_push(&ui, Style_Environment{
			accessibility=Accessibility_Appearance_Preferences{reduce_motion=true}, accessibility_set=true,
		})
	}
	if fixture.header_height > 0 {
		container_begin_simple(&ui, .Container, key="continuity-header",
			style=layout_style(.Row, width=300, height=fixture.header_height))
		container_end(&ui)
	}
	strip = container_begin_simple(&ui, .Container, key="continuity-strip",
		style=layout_style(.Row, width=fixture.width if fixture.width > 0 else 240, height=30, gap=4, clip=true))
	if fixture.declare { _ = motion_continuity_declare(rt, strip) }
	for value in fixture.order {
		width := CONTINUITY_ITEM_WIDTH
		if value == fixture.selected_width { width += 12 }
		item := surface_begin(&ui, surface_core_color_role(.Accent), key=key_u64(value),
			style=layout_style(.Row, width=width, height=30, clip=true), fill=Color{0.3, 0.5, 0.7, 1})
		surface_end(&ui)
		items[value] = item
	}
	container_end(&ui)
	if scope.active { style_environment_pop(&ui, scope) }
	container_end(&ui)
	end_frame(&ui)
	return
}

continuity_test_offset :: proc(rt: ^Runtime, id: Node_ID) -> [2]f32 {
	owner, found := rt.motion_owners[id]
	if !found { return {} }
	return owner.presented_translation
}

continuity_test_runtime :: proc() -> Runtime {
	rt := new_runtime(Rect{0, 0, 300, 200})
	_ = motion_clock_set_time(&rt, 0)
	return rt
}

// continuity_test_matches_snap compares resting output with a runtime that was
// built directly in the final state, so no residue of the movement survives.
continuity_test_matches_snap :: proc(t: ^testing.T, rt: ^Runtime, fixture: Continuity_Fixture, scale: f32 = 1) {
	fresh := continuity_test_runtime()
	defer destroy_runtime(&fresh)
	if scale != 1 { _ = set_presentation_scale(&fresh, scale, scale) }
	_, _ = continuity_test_build(&fresh, fixture)
	if !testing.expect(t, len(rt.display) == len(fresh.display), "settled display should have the snap command count") { return }
	// Retained paint order can differ between a reordered and a fresh tree only
	// if composition is wrong, so compare position by position.
	for command, index in rt.display {
		other := fresh.display[index]
		testing.expectf(t, command.bounds == other.bounds && command.clip == other.clip &&
			command.translation == other.translation && command.opacity == other.opacity,
			"command %d differs after settling at scale %.2f: %v %v %v vs %v %v %v", index, scale,
			command.bounds, command.clip, command.translation, other.bounds, other.clip, other.translation)
	}
}

@(test)
test_continuity_reorder_slides_from_old_position_without_relayout :: proc(t: ^testing.T) {
	rt := continuity_test_runtime()
	defer destroy_runtime(&rt)
	_, items := continuity_test_build(&rt, {order={1, 2, 3}, declare=true})
	testing.expect(t, len(rt.motion_owners) == 0, "first appearance must not move")
	after := Continuity_Fixture{order={3, 1, 2}, declare=true}
	_, items = continuity_test_build(&rt, after)

	// The target layout is final immediately; only paint is displaced.
	testing.expect(t, rt.nodes[items[3]].bounds.x == 0 && rt.nodes[items[1]].bounds.x == CONTINUITY_STEP,
		"layout should hold the new order at once")
	testing.expect(t, continuity_test_offset(&rt, items[3]) == [2]f32{2*CONTINUITY_STEP, 0} &&
		continuity_test_offset(&rt, items[1]) == [2]f32{-CONTINUITY_STEP, 0} &&
		continuity_test_offset(&rt, items[2]) == [2]f32{-CONTINUITY_STEP, 0},
		"each child should start exactly where it was visible")
	command, found := motion_acceptance_find_command(&rt, items[3])
	testing.expect(t, found && command.translation[0] == 2*CONTINUITY_STEP, "paint should carry the displacement")
	before := rt.stats
	at := Motion_Time(0)
	for _ in 0..<120 {
		at += 16_666_667
		tick := motion_tick(&rt, at)
		testing.expect(t, tick.status == .Ok, "sampling should succeed")
		ui := UI{runtime=&rt}
		if rt.presentation_pending {
			rt.frame_open = true
			end_presentation_frame(&ui)
		}
		if tick.active_owners == 0 { break }
	}
	testing.expect(t, rt.stats.reconcile_nodes_visited == before.reconcile_nodes_visited &&
		rt.stats.frames_built == before.frames_built && rt.stats.layout_updates == before.layout_updates &&
		rt.stats.measure_requests == before.measure_requests,
		"pure movement must add no description, reconcile, measure or layout work")
	testing.expect(t, motion_activity(&rt).active_owners == 0, "movement should settle")
	testing.expect(t, len(rt.motion_owners) == 0, "records created only for continuity are released at rest")
	continuity_test_matches_snap(t, &rt, after)
}

@(test)
test_continuity_is_opt_in_and_ends_when_no_longer_declared :: proc(t: ^testing.T) {
	rt := continuity_test_runtime()
	defer destroy_runtime(&rt)
	_, _ = continuity_test_build(&rt, {order={1, 2}})
	_, _ = continuity_test_build(&rt, {order={2, 1}})
	testing.expect(t, rt.motion_continuity == nil && len(rt.motion_owners) == 0,
		"an undeclared container should snap and allocate nothing")

	_, _ = continuity_test_build(&rt, {order={2, 1}, declare=true})
	_, items := continuity_test_build(&rt, {order={1, 2}, declare=true})
	testing.expect(t, continuity_test_offset(&rt, items[1])[0] == CONTINUITY_STEP, "declared reorder should move")
	_, items = continuity_test_build(&rt, {order={1, 2}})
	testing.expect(t, len(rt.motion_owners) == 0 && len(rt.motion_continuity.scopes) == 0 &&
		len(rt.motion_continuity.anchors) == 0, "ending the scope snaps in-flight movement and drops anchors")
	command, found := motion_acceptance_find_command(&rt, items[1])
	testing.expect(t, found && command.translation[0] == 0, "the snapped frame must be composed")
}

@(test)
test_continuity_retarget_preserves_presented_position_and_velocity :: proc(t: ^testing.T) {
	rt := continuity_test_runtime()
	defer destroy_runtime(&rt)
	_, items := continuity_test_build(&rt, {order={1, 2, 3}, declare=true})
	_, _ = continuity_test_build(&rt, {order={2, 3, 1}, declare=true})
	_ = motion_tick(&rt, 40_000_000)
	owner := rt.motion_owners[items[1]]
	visible := rt.nodes[items[1]].bounds.x+owner.presented_translation[0]
	velocity := motion_translation_sample(owner.translation, 40_000_000).velocity
	testing.expect(t, velocity.x != 0, "the response should be moving")

	_, items = continuity_test_build(&rt, {order={2, 1, 3}, declare=true})
	owner = rt.motion_owners[items[1]]
	next_visible := rt.nodes[items[1]].bounds.x+owner.presented_translation[0]
	next_velocity := motion_translation_sample(owner.translation, 40_000_000).velocity
	testing.expectf(t, abs(next_visible-visible) < 0.001, "visible position jumped from %.4f to %.4f", visible, next_visible)
	testing.expectf(t, abs(next_velocity.x-velocity.x) < 1e-9, "velocity changed from %v to %v", velocity.x, next_velocity.x)
	_ = motion_tick(&rt, 5_000_000_000)
	testing.expect(t, len(rt.motion_owners) == 0, "a movement that was turned holds no record once it settles")
}

@(test)
test_continuity_membership_changes_move_survivors_only :: proc(t: ^testing.T) {
	rt := continuity_test_runtime()
	defer destroy_runtime(&rt)
	_, items := continuity_test_build(&rt, {order={1, 2, 3}, declare=true})
	removed := items[1]
	_, items = continuity_test_build(&rt, {order={2, 3}, declare=true})
	testing.expect(t, continuity_test_offset(&rt, items[2])[0] == CONTINUITY_STEP &&
		continuity_test_offset(&rt, items[3])[0] == CONTINUITY_STEP, "survivors close the gap")
	_, still_anchored := rt.motion_continuity.anchors[removed]
	testing.expect(t, !still_anchored, "a retired child keeps no anchor")

	retired := items[2]
	_, items = continuity_test_build(&rt, {order={4, 3}, declare=true})
	testing.expect(t, continuity_test_offset(&rt, items[4]) == [2]f32{}, "a new child appears at its target")
	_, retained := rt.motion_owners[retired]
	testing.expect(t, !retained, "retirement during movement releases the record")
}

@(test)
test_continuity_snaps_when_size_viewport_or_layout_source_changes :: proc(t: ^testing.T) {
	rt := continuity_test_runtime()
	defer destroy_runtime(&rt)
	_, items := continuity_test_build(&rt, {order={1, 2}, declare=true})

	// Item 1 grows: it keeps its origin and item 2 slides because its size held.
	_, items = continuity_test_build(&rt, {order={1, 2}, declare=true, selected_width=1})
	testing.expect(t, continuity_test_offset(&rt, items[1]) == [2]f32{} &&
		continuity_test_offset(&rt, items[2]) == [2]f32{-12, 0}, "only stable geometry translates")

	// Item 2 now resizes while in flight and must stop immediately.
	_, items = continuity_test_build(&rt, {order={1, 2}, declare=true, selected_width=2})
	testing.expect(t, continuity_test_offset(&rt, items[2]) == [2]f32{}, "a resized child snaps")

	// A reorder that arrives with a new viewport does not start movement.
	rt.viewport = Rect{0, 0, 320, 200}
	_, items = continuity_test_build(&rt, {order={2, 1}, declare=true, selected_width=2})
	testing.expect(t, continuity_test_offset(&rt, items[1]) == [2]f32{} &&
		continuity_test_offset(&rt, items[2]) == [2]f32{}, "viewport changes snap")

	// Movement already in flight survives a viewport change.
	_, items = continuity_test_build(&rt, {order={1, 2}, declare=true})
	_, items = continuity_test_build(&rt, {order={2, 1}, declare=true})
	flight := continuity_test_offset(&rt, items[1])
	testing.expect(t, flight[0] != 0, "reorder should be in flight")
	rt.viewport = Rect{0, 0, 300, 200}
	_, items = continuity_test_build(&rt, {order={2, 1}, declare=true})
	testing.expect(t, continuity_test_offset(&rt, items[1]) == flight, "resize mid-motion keeps the residual")
	testing.expect(t, motion_diagnostics_stats(&rt).continuity_snaps > 0, "snaps are inspectable")
}

@(test)
test_continuity_honors_reduced_motion_including_midflight :: proc(t: ^testing.T) {
	rt := continuity_test_runtime()
	defer destroy_runtime(&rt)
	_, _ = continuity_test_build(&rt, {order={1, 2}, declare=true, reduce_motion=true})
	_, items := continuity_test_build(&rt, {order={2, 1}, declare=true, reduce_motion=true})
	testing.expect(t, len(rt.motion_owners) == 0, "reduced motion snaps spatial movement")

	_, items = continuity_test_build(&rt, {order={2, 1}, declare=true})
	_, items = continuity_test_build(&rt, {order={1, 2}, declare=true})
	testing.expect(t, continuity_test_offset(&rt, items[1])[0] != 0, "movement returns with the preference off")
	_, items = continuity_test_build(&rt, {order={1, 2}, declare=true, reduce_motion=true})
	testing.expect(t, len(rt.motion_owners) == 0, "turning reduced motion on stops movement in flight")
}

@(test)
test_continuity_is_parent_local_and_nested_scopes_do_not_double_translate :: proc(t: ^testing.T) {
	rt := continuity_test_runtime()
	defer destroy_runtime(&rt)
	_, _ = continuity_test_build(&rt, {order={1, 2}, declare=true})
	_, items := continuity_test_build(&rt, {order={1, 2}, declare=true, header_height=24})
	testing.expect(t, continuity_test_offset(&rt, items[1]) == [2]f32{},
		"moving the scope itself is not movement of its children")

	build :: proc(rt: ^Runtime, groups, rows: []u64) -> (group_ids, row_ids: map[u64]Node_ID) {
		group_ids = make(map[u64]Node_ID, allocator=context.temp_allocator)
		row_ids = make(map[u64]Node_ID, allocator=context.temp_allocator)
		invalidate_root(rt, "nested continuity fixture")
		ui, ready := begin_frame(rt)
		if !ready { return }
		root := container_begin_simple(&ui, .Root, key="nested-root", style=layout_style(.Column, width=300, height=200))
		_ = motion_continuity_declare(rt, root)
		for group in groups {
			id := container_begin_simple(&ui, .Container, key=key_u64(group),
				style=layout_style(.Column, width=200, height=60))
			group_ids[group] = id
			if group == 1 {
				_ = motion_continuity_declare(rt, id)
				for row in rows {
					leaf := surface_begin(&ui, surface_core_color_role(.Accent), key=key_u64(row),
						style=layout_style(.Row, width=80, height=20), fill=Color{0.4, 0.4, 0.4, 1})
					surface_end(&ui)
					row_ids[row] = leaf
				}
			}
			container_end(&ui)
		}
		container_end(&ui)
		end_frame(&ui)
		return
	}
	nested := continuity_test_runtime()
	defer destroy_runtime(&nested)
	_, _ = build(&nested, {1, 2}, {10, 11})
	groups, rows := build(&nested, {2, 1}, {11, 10})
	testing.expect(t, continuity_test_offset(&nested, groups[1]) == [2]f32{0, -60} &&
		continuity_test_offset(&nested, rows[10]) == [2]f32{0, -20},
		"each level carries only its own parent-local delta")
	command, found := motion_acceptance_find_command(&nested, rows[10])
	// Row 10 was at y=0 and is now laid out at y=80; both levels compose once.
	testing.expect(t, found && command.bounds.y == 80 && command.translation == [2]f32{0, -80},
		"composed paint starts exactly where the row was visible")
}

@(test)
test_continuity_right_to_left_anchors_to_the_content_start :: proc(t: ^testing.T) {
	rt := continuity_test_runtime()
	defer destroy_runtime(&rt)
	_, _ = continuity_test_build(&rt, {order={1, 2}, declare=true, direction=.Right_To_Left, width=100})
	_, items := continuity_test_build(&rt, {order={1, 2}, declare=true, direction=.Right_To_Left, width=200})
	testing.expect(t, continuity_test_offset(&rt, items[1]) == [2]f32{} && continuity_test_offset(&rt, items[2]) == [2]f32{},
		"widening an RTL scope does not displace its children")
	right_before := rt.nodes[items[1]].bounds.x
	_, items = continuity_test_build(&rt, {order={2, 1}, declare=true, direction=.Right_To_Left, width=200})
	testing.expect(t, continuity_test_offset(&rt, items[1]) == [2]f32{right_before-rt.nodes[items[1]].bounds.x, 0} &&
		continuity_test_offset(&rt, items[1])[0] == CONTINUITY_STEP, "RTL movement keeps screen-space direction")
}

continuity_test_scroller :: proc(rt: ^Runtime, order: []u64) -> (region: Node_ID, items: map[u64]Node_ID) {
	items = make(map[u64]Node_ID, allocator=context.temp_allocator)
	invalidate_root(rt, "scrolled continuity fixture")
	ui, ready := begin_frame(rt)
	if !ready { return }
	container_begin_simple(&ui, .Root, key="scroll-root", style=layout_style(.Column, width=300, height=200))
	scroll := scroll_region_begin(&ui, key=key_string("scroll"), content_height=f32(len(order))*20,
		style=layout_style(.Column, width=200, height=60, clip=true), axes=.Vertical, scrollbars=.Hidden)
	region = scroll.id
	_ = motion_continuity_declare(rt, region)
	for value in order {
		item := surface_begin(&ui, surface_core_color_role(.Accent), key=key_u64(value),
			style=layout_style(.Row, width=100, height=20), fill=Color{0.5, 0.3, 0.2, 1})
		surface_end(&ui)
		items[value] = item
	}
	scroll_region_end(&ui)
	container_end(&ui)
	end_frame(&ui)
	return
}

@(test)
test_continuity_ignores_scrolling_and_measures_rows_in_content_space :: proc(t: ^testing.T) {
	rt := continuity_test_runtime()
	defer destroy_runtime(&rt)
	order := []u64{1, 2, 3, 4, 5, 6}
	region, _ := continuity_test_scroller(&rt, order)
	testing.expect(t, scroll_region_set_offset(&rt, region, 30), "fixture should scroll")
	_, items := continuity_test_scroller(&rt, order)
	testing.expect(t, len(rt.motion_owners) == 0, "scrolling is not layout movement")

	swapped := []u64{2, 1, 3, 4, 5, 6}
	_, items = continuity_test_scroller(&rt, swapped)
	testing.expect(t, continuity_test_offset(&rt, items[1]) == [2]f32{0, -20}, "reorder while scrolled moves one row")
	command, found := motion_acceptance_find_command(&rt, items[1])
	testing.expect(t, found && command.clip.y == 0 && command.clip.h <= 60, "the scroll viewport still clips")

	testing.expect(t, scroll_region_set_offset(&rt, region, 10), "fixture should scroll mid-motion")
	_, items = continuity_test_scroller(&rt, swapped)
	testing.expect(t, continuity_test_offset(&rt, items[1]) == [2]f32{0, -20}, "scrolling mid-motion keeps the residual")
}

@(test)
test_continuity_virtual_list_reorders_but_does_not_move_on_realization :: proc(t: ^testing.T) {
	build :: proc(rt: ^Runtime, order: []u64) -> (list: Virtual_List_Handle, items: map[u64]Node_ID) {
		items = make(map[u64]Node_ID, allocator=context.temp_allocator)
		invalidate_root(rt, "virtual continuity fixture")
		ui, ready := begin_frame(rt)
		if !ready { return }
		container_begin_simple(&ui, .Root, key="virtual-root", style=layout_style(.Column, width=300, height=200))
		list = virtual_list_begin(&ui, len(order), 20, key=key_string("virtual-list"),
			style=layout_style(.Column, width=200, height=60), scrollbars=.Hidden)
		_ = motion_continuity_declare(rt, list.content)
		for index in list.first..<list.last {
			item := surface_begin(&ui, surface_core_color_role(.Accent), key=key_u64(order[index]),
				style=layout_style(.Row, width=100, height=20), fill=Color{0.2, 0.3, 0.2, 1})
			surface_end(&ui)
			items[order[index]] = item
		}
		virtual_list_end(&ui, list)
		container_end(&ui)
		end_frame(&ui)
		return
	}
	rt := continuity_test_runtime()
	defer destroy_runtime(&rt)
	order := []u64{1, 2, 3, 4, 5, 6, 7, 8}
	list, _ := build(&rt, order)
	testing.expect(t, scroll_region_set_offset(&rt, list.scroll.id, 50), "fixture should scroll")
	list, _ = build(&rt, order)
	testing.expect(t, len(rt.motion_owners) == 0, "scrolling and newly realized rows do not move")
	_, items := build(&rt, {1, 2, 4, 3, 5, 6, 7, 8})
	testing.expect(t, continuity_test_offset(&rt, items[3]) == [2]f32{0, -20} &&
		continuity_test_offset(&rt, items[4]) == [2]f32{0, 20}, "realized rows slide on reorder")
}

@(test)
test_continuity_settles_to_the_snap_output_at_fractional_scales :: proc(t: ^testing.T) {
	for scale in ([4]f32{1, 1.25, 1.5, 2}) {
		rt := continuity_test_runtime()
		defer destroy_runtime(&rt)
		_ = set_presentation_scale(&rt, scale, scale)
		_, _ = continuity_test_build(&rt, {order={1, 2, 3}, declare=true})
		after := Continuity_Fixture{order={3, 2, 1}, declare=true}
		_, items := continuity_test_build(&rt, after)
		testing.expectf(t, continuity_test_offset(&rt, items[3]) == [2]f32{2*CONTINUITY_STEP, 0},
			"displacement stays in logical units at scale %.2f", scale)
		_ = motion_tick(&rt, 5_000_000_000)
		ui := UI{runtime=&rt}
		rt.frame_open = true
		end_presentation_frame(&ui)
		testing.expectf(t, len(rt.motion_owners) == 0, "movement settles at scale %.2f", scale)
		continuity_test_matches_snap(t, &rt, after, scale)
	}
}

@(test)
test_continuity_composes_with_explicit_translation_and_keeps_its_owner :: proc(t: ^testing.T) {
	rt := continuity_test_runtime()
	defer destroy_runtime(&rt)
	_, items := continuity_test_build(&rt, {order={1, 2}, declare=true})
	handle, status := motion_owner_begin(&rt, items[1])
	testing.expect(t, status == .Ok, "explicit owner")
	testing.expect(t, motion_target_translation(&rt, handle, {0, 6}, DEFAULT_MOTION_THEME_POLICY.translation, .Snap, 0) == .Ok,
		"explicit resting offset")
	_, items = continuity_test_build(&rt, {order={2, 1}, declare=true})
	testing.expect(t, continuity_test_offset(&rt, items[1]) == [2]f32{-CONTINUITY_STEP, 6},
		"continuity displaces around the caller's translation target")
	_ = motion_tick(&rt, 5_000_000_000)
	testing.expect(t, motion_owner_is_current(&rt, handle) && continuity_test_offset(&rt, items[1]) == [2]f32{0, 6},
		"a caller-held owner survives with its own target")
}

@(test)
test_continuity_without_a_clock_snaps_and_key_churn_stays_bounded :: proc(t: ^testing.T) {
	unclocked := new_runtime(Rect{0, 0, 300, 200})
	defer destroy_runtime(&unclocked)
	_, _ = continuity_test_build(&unclocked, {order={1, 2}, declare=true})
	_, _ = continuity_test_build(&unclocked, {order={2, 1}, declare=true})
	testing.expect(t, len(unclocked.motion_owners) == 0 && motion_diagnostics_stats(&unclocked).failures > 0,
		"without a clock the runtime snaps and says why")

	rt := continuity_test_runtime()
	defer destroy_runtime(&rt)
	at := Motion_Time(0)
	for step in 0..<64 {
		base := u64(step%7)
		order := []u64{base+1, (base+3)%7+1, (base+5)%7+1, (base+6)%7+1}
		if step%2 == 1 { order[0], order[3] = order[3], order[0] }
		_, _ = continuity_test_build(&rt, {order=order, declare=true})
		testing.expect(t, len(rt.motion_owners) <= 4 && len(rt.motion_continuity.anchors) <= 4,
			"records and anchors track only live children")
		at += 20_000_000
		_ = motion_tick(&rt, at)
	}
	_ = motion_tick(&rt, at+5_000_000_000)
	testing.expect(t, len(rt.motion_owners) == 0 && motion_activity(&rt).active_owners == 0,
		"churn leaves no record behind at rest")
}

@(test)
test_tab_bar_layout_continuity_moves_stable_width_tabs :: proc(t: ^testing.T) {
	build :: proc(rt: ^Runtime, order: []u64) -> []Node_ID {
		invalidate_root(rt, "tab continuity fixture")
		ui, ready := begin_frame(rt)
		if !ready { return nil }
		container_begin_simple(&ui, .Root, key="tabs-root", style=layout_style(.Column, width=600, height=100))
		items := make([]Tab_Bar_Item, len(order), allocator=context.temp_allocator)
		for value, index in order {
			items[index] = Tab_Bar_Item{key=key_u64(value), label="Tab", closable=true}
		}
		options := DEFAULT_TAB_BAR_OPTIONS
		options.layout_continuity = true
		options.animate_drag_reorder = true
		result := tab_bar(&ui, key_string("tabs"), items, options,
			layout_style(.Column, width=600, height=38, clip=true))
		container_end(&ui)
		end_frame(&ui)
		return result.item_nodes
	}
	rt := new_runtime(Rect{0, 0, 600, 100})
	defer destroy_runtime(&rt)
	_ = motion_clock_set_time(&rt, 0)
	_ = build(&rt, {1, 2, 3})
	// The first description estimates the viewport; settle that before reordering.
	_ = build(&rt, {1, 2, 3})
	testing.expect(t, len(rt.motion_owners) == 0, "first layout must not move tabs")
	nodes := build(&rt, {2, 3, 1})
	width := rt.nodes[nodes[0]].bounds.w
	testing.expect(t, continuity_test_offset(&rt, nodes[2]) == [2]f32{-2*(width+1), 0} &&
		continuity_test_offset(&rt, nodes[0]) == [2]f32{width+1, 0}, "tabs slide from their old slots")
	_ = motion_tick(&rt, 5_000_000_000)
	// Three tabs share the bar; with two they widen, so closing one snaps.
	nodes = build(&rt, {2, 3})
	testing.expect(t, len(nodes) == 2 && rt.nodes[nodes[0]].bounds.w != width &&
		continuity_test_offset(&rt, nodes[1]) == [2]f32{}, "tabs that change width snap")
}

@(test)
test_continuity_sub_tolerance_movement_leaves_no_record :: proc(t: ^testing.T) {
	rt := continuity_test_runtime()
	defer destroy_runtime(&rt)
	_, _ = continuity_test_build(&rt, {order={1}, declare=true, width=100, direction=.Right_To_Left})
	strip, items := continuity_test_build(&rt, {order={1}, declare=true, width=100, direction=.Right_To_Left})
	anchor := rt.motion_continuity.anchors[items[1]]
	anchor.position[0] += 0.05
	rt.motion_continuity.anchors[items[1]] = anchor
	_, items = continuity_test_build(&rt, {order={1}, declare=true, width=100, direction=.Right_To_Left})
	// Whether or not the response reports itself active, a record must either be
	// released at once or be visible to the host so that a tick releases it.
	testing.expect(t, strip != 0 && (len(rt.motion_owners) == 0 || motion_activity(&rt).active_owners == len(rt.motion_owners)),
		"an imperceptible shift leaves nothing the scheduler cannot see")
	_ = motion_tick(&rt, 5_000_000_000)
	testing.expect(t, len(rt.motion_owners) == 0, "an imperceptible shift allocates no lasting record")
}

@(test)
test_continuity_keeps_hit_targets_at_the_new_layout :: proc(t: ^testing.T) {
	build :: proc(rt: ^Runtime, order: []u64) -> (items: map[u64]Node_ID) {
		items = make(map[u64]Node_ID, allocator=context.temp_allocator)
		invalidate_root(rt, "hit continuity fixture")
		ui, ready := begin_frame(rt)
		if !ready { return }
		container_begin_simple(&ui, .Root, key="hit-root", style=layout_style(.Column, width=300, height=100))
		row := container_begin_simple(&ui, .Container, key="hit-row", style=layout_style(.Row, width=300, height=30))
		_ = motion_continuity_declare(rt, row)
		for value in order {
			id, _ := button_begin(&ui, "B", key=key_u64(value), style=layout_style(.Row, width=40, height=30))
			button_end(&ui)
			items[value] = id
		}
		container_end(&ui)
		container_end(&ui)
		end_frame(&ui)
		return
	}
	rt := continuity_test_runtime()
	defer destroy_runtime(&rt)
	items := build(&rt, {1, 2})
	testing.expect(t, hit_test(&rt, 10, 10) == items[1], "fixture should hit the first button")
	items = build(&rt, {2, 1})
	testing.expect(t, continuity_test_offset(&rt, items[2])[0] == 40, "button 2 is still painted on the right")
	testing.expect(t, hit_test(&rt, 10, 10) == items[2] && hit_test(&rt, 50, 10) == items[1],
		"input follows the committed order immediately")
}

@(test)
test_continuity_does_not_chase_direct_manipulation_or_retained_layout :: proc(t: ^testing.T) {
	build :: proc(rt: ^Runtime) -> (divider, item: Node_ID) {
		invalidate_root(rt, "split continuity fixture")
		ui, ready := begin_frame(rt)
		if !ready { return }
		container_begin_simple(&ui, .Root, key="drag-root", style=layout_style(.Row, width=400, height=100))
		split := split_begin(&ui, key_string("drag-split"), .Horizontal, 200, min_first=40, min_second=40,
			style=layout_style(.Row, grow=1, height=100, clip=true))
		_ = split_first_begin(&ui, split)
		row := container_begin_simple(&ui, .Container, key="drag-row",
			style=layout_style(.Row, grow=1, height=30, justify=.End))
		_ = motion_continuity_declare(rt, row)
		item = surface_begin(&ui, surface_core_color_role(.Accent), key="drag-item",
			style=layout_style(.Row, width=30, height=30), fill=Color{0.6, 0.6, 0.2, 1})
		surface_end(&ui)
		container_end(&ui)
		split_first_end(&ui, split)
		divider = split_divider(&ui, split, thickness=2, hit_size=10)
		_ = split_second_begin(&ui, split)
		split_second_end(&ui, split)
		split_end(&ui, split)
		container_end(&ui)
		end_frame(&ui)
		return
	}
	rt := new_runtime(Rect{0, 0, 400, 100})
	defer destroy_runtime(&rt)
	_ = motion_clock_set_time(&rt, 0)
	divider, item := build(&rt)
	_, _ = build(&rt)
	before := rt.nodes[item].bounds.x
	x := rt.nodes[divider].bounds.x+1
	_ = process_pointer(&rt, Pointer_Event{kind=.Down, x=x, y=50, button=POINTER_BUTTON_PRIMARY})
	_ = process_pointer(&rt, Pointer_Event{kind=.Move, x=x+40, y=50, button=POINTER_BUTTON_PRIMARY})
	if !rt.invalidated && rt.presentation_pending {
		ui := UI{runtime=&rt}
		rt.frame_open = true
		end_presentation_frame(&ui)
	}
	_, item = build(&rt)
	testing.expect(t, rt.nodes[item].bounds.x != before, "the drag should move the right-justified item")
	testing.expect(t, len(rt.motion_owners) == 0, "content never lags behind a splitter drag")

	_ = process_pointer(&rt, Pointer_Event{kind=.Move, x=x+60, y=50, button=POINTER_BUTTON_PRIMARY})
	_, item = build(&rt)
	testing.expect(t, len(rt.motion_owners) == 0, "a description during the drag still snaps")
}
