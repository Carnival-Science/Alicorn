#+build !js
package alicorn

import "core:mem"
import "core:testing"

SCROLL_FOCUS_TEST_ENTITY :: Semantic_ID{namespace=143, value=1}

scroll_focus_test_thumb_paint_color :: proc(rt: ^Runtime, owner: Node_ID, thumb: Rect) -> (Color, bool) {
	for command in rt.display {
		if command.owner != owner || command.bounds != thumb { continue }
		if color, ok := paint_surface_color(command); ok { return color, true }
	}
	return {}, false
}

@(test)
test_scrollbar_extension_thumb_role_paints_hover_press_and_theme_updates_without_geometry_changes :: proc(t: ^testing.T) {
	rt := new_runtime(Rect{0, 0, 240, 140})
	defer destroy_runtime(&rt)
	role := style_extension_color_role_id("test.scroll", "thumb")
	first_tokens := [1]Color{Color{0.1, 0.2, 0.8, 1}}
	second_tokens := [1]Color{Color{0.7, 0.1, 0.2, 1}}
	role_bindings := [1]Style_Extension_Color_Role_Binding{{
		role=role, token=Style_Color_Token_ID(1),
	}}
	first_theme := DEFAULT_STYLE_THEME
	first_theme.color_tokens = first_tokens[:]
	first_theme.extension_color_roles = role_bindings[:]
	first_theme.colors[int(Style_Color_Role.Accent_Hover)] = Color{0.2, 0.8, 0.3, 1}
	first_theme.colors[int(Style_Color_Role.Accent_Pressed)] = Color{0.9, 0.3, 0.2, 1}
	first_theme.scrollbar_recipe.hovered_thumb = Style_Color_Transform{role=.Accent_Hover, mix=1}
	first_theme.scrollbar_recipe.pressed_thumb = Style_Color_Transform{role=.Accent_Pressed, mix=1}
	first_theme_id := style_theme_register(&rt, first_theme)
	if !testing.expect(t, first_theme_id != 0, "scrollbar extension theme should register") { return }

	ui, build := begin_frame(&rt)
	if !build { testing.expect(t, false, "the custom scrollbar region should describe"); return }
	container_begin_simple(&ui, .Root, label="custom-scroll-root", key=key_string("custom-scroll-root"),
		style=layout_style(.Column, width=240, height=140))
	environment_scope := style_environment_push(&ui, Style_Environment{theme=first_theme_id})
	region := scroll_region_begin(&ui, key=key_string("custom-scroll-region"),
		viewport_width=180, viewport_height=80, content_width=120, content_height=360,
		style=layout_style(.Column, width=180, height=80), axes=.Vertical, scrollbars=.Always,
		scrollbar_thumb_role=role)
	text(&ui, "Scrollable contents", key=key_string("custom-scroll-content"), style=layout_style(.Column, height=360))
	scroll_region_end(&ui)
	style_environment_pop(&ui, environment_scope)
	container_end(&ui)
	end_frame(&ui)
	if !testing.expect(t, region.id != 0, "the Scroll_Region should be retained") { return }
	node := rt.nodes[region.id]
	geometry := [3]Rect{node.scrollbar_vertical_track, node.scrollbar_vertical_thumb, node.bounds}
	testing.expect(t, node.scrollbar_vertical_visible && node.scrollbar_vertical_thumb.h > 0,
		"fixture must resolve a real vertical track and thumb")
	base, base_ok := scroll_focus_test_thumb_paint_color(&rt, region.id, node.scrollbar_vertical_thumb)
	testing.expect(t, base_ok && base == Color{0.1, 0.2, 0.8, 1},
		"the per-region extension role should override the recipe thumb color")

	x := node.scrollbar_vertical_thumb.x+node.scrollbar_vertical_thumb.w*0.5
	y := node.scrollbar_vertical_thumb.y+node.scrollbar_vertical_thumb.h*0.5
	_ = process_pointer(&rt, Pointer_Event{kind=.Move, x=x, y=y})
	update_paint(&rt)
	node = rt.nodes[region.id]
	hovered, hovered_ok := scroll_focus_test_thumb_paint_color(&rt, region.id, node.scrollbar_vertical_thumb)
	testing.expect(t, node.hovered && hovered_ok && hovered == first_theme.colors[int(Style_Color_Role.Accent_Hover)],
		"moving over the scrollbar thumb should reach its retained hover transform without turning the strip into an ordinary hit target")

	_ = process_pointer(&rt, Pointer_Event{kind=.Down, x=x, y=y, button=POINTER_BUTTON_PRIMARY})
	update_paint(&rt)
	node = rt.nodes[region.id]
	pressed_expected := color_mix(
		first_theme.colors[int(Style_Color_Role.Accent_Hover)],
		first_theme.colors[int(Style_Color_Role.Accent_Pressed)],
		1,
	)
	pressed, pressed_ok := scroll_focus_test_thumb_paint_color(&rt, region.id, node.scrollbar_vertical_thumb)
	testing.expect(t, rt.scrollbar_drag_node == region.id && pressed_ok && pressed == pressed_expected,
		"dragging the thumb should compose hover and pressed recipe transforms")

	second_theme := first_theme
	second_theme.color_tokens = second_tokens[:]
	testing.expect(t, style_theme_replace(&rt, first_theme_id, second_theme) == .Replaced,
		"the live theme should accept a valid color-role replacement")
	update_paint(&rt)
	node = rt.nodes[region.id]
	after_theme, after_theme_ok := scroll_focus_test_thumb_paint_color(&rt, region.id, node.scrollbar_vertical_thumb)
	second_pressed_expected := color_mix(
		second_theme.colors[int(Style_Color_Role.Accent_Hover)],
		second_theme.colors[int(Style_Color_Role.Accent_Pressed)],
		1,
	)
	testing.expect(t, after_theme_ok && after_theme == second_pressed_expected &&
		[3]Rect{node.scrollbar_vertical_track, node.scrollbar_vertical_thumb, node.bounds} == geometry,
		"theme replacement should update the custom thumb appearance while preserving logical track, thumb, and region geometry")

	_ = process_pointer(&rt, Pointer_Event{kind=.Up, x=x, y=y, button=POINTER_BUTTON_PRIMARY})
	_ = process_pointer(&rt, Pointer_Event{kind=.Move, x=220, y=120})
	update_paint(&rt)
	node = rt.nodes[region.id]
	settled, settled_ok := scroll_focus_test_thumb_paint_color(&rt, region.id, node.scrollbar_vertical_thumb)
	testing.expect(t, !node.hovered && rt.scrollbar_drag_node == 0 && settled_ok && settled == Color{0.7, 0.1, 0.2, 1},
		"pointer exit and release should restore the new theme's base thumb color and clear interaction state")
}

scroll_focus_test_describe :: proc(ui: ^UI, visual: Scroll_Focus_Visual, use_default, realize_semantic: bool) {
	style := layout_style(.Column, width=240, height=72)
	location := #location()
	region: Scroll_Region_Handle
	if use_default {
		// Exercise the public default by actually omitting the option.
		region = scroll_region_begin(ui, key=key_string("scroll-focus-owner"),
			viewport_height=72, content_height=240, style=style, scrollbars=.Hidden, focusable=true, loc=location)
	} else {
		region = scroll_region_begin(ui, key=key_string("scroll-focus-owner"),
			viewport_height=72, content_height=240, style=style, scrollbars=.Hidden,
			focusable=true, focus_visual=visual, loc=location)
	}
	_ = text_input_target(ui, region.id)
	_ = semantic_description(ui, .Text_Area, "Source editor", value="source",
		actions={.Focus, .Set_Text_Selection, .Replace_Selected_Text})
	// Caller-owned active-line and caret surfaces must survive suppression of
	// the generic outline. No font/native host is required for this fixture.
	container_begin(ui, .Container, key=key_string("scroll-focus-line"),
		style=layout_style(.Row, width=240, height=24), color=Color{0.1, 0.2, 0.3, 1})
	if realize_semantic { _ = semantic_bind(ui, SCROLL_FOCUS_TEST_ENTITY) }
	container_begin(ui, .Container, key=key_string("scroll-focus-caret"),
		style=layout_style(width=2, height=16), color=Color{0.9, 0.9, 0.9, 1})
	container_end(ui)
	container_end(ui)
	scroll_region_end(ui)
}

scroll_focus_test_render :: proc(
	rt: ^Runtime,
	visual := Scroll_Focus_Visual.Outline,
	use_default := false,
	include_owner := true,
	cache_revision: u64 = 0,
	realize_semantic := false,
) -> Node_ID {
	invalidate_root(rt, "scroll focus presentation fixture")
	ui, build := begin_frame(rt)
	if !build { return 0 }
	container_begin(&ui, .Root, key=key_string("scroll-focus-root"),
		style=layout_style(.Column, width=320, height=120))
	if cache_revision == 0 {
		if include_owner { scroll_focus_test_describe(&ui, visual, use_default, realize_semantic) }
	} else {
		cache, reused := region_begin(&ui, "scroll-focus-cache", cache_revision,
			style=layout_style(.Column, width=240, height=72))
		if cache != 0 && !reused {
			if include_owner { scroll_focus_test_describe(&ui, visual, use_default, realize_semantic) }
			region_end(&ui, cache, false, 0)
		}
	}
	container_end(&ui)
	end_frame(&ui)
	owner, _ := node_by_key(rt, key_string("scroll-focus-owner"), .Scroll_Region)
	return owner
}

scroll_focus_test_outline_count :: proc(rt: ^Runtime, owner: Node_ID) -> int {
	node, found := rt.nodes[owner]
	if !found { return 0 }
	focus_color := style_environment_color(rt, node.style_environment, .Focus)
	count := 0
	// The composed list holds the outline wherever it was painted.
	for command in rt.display {
		if command.owner != owner { continue }
		if color, ok := paint_surface_color(command); ok && color == focus_color { count += 1 }
	}
	return count
}

@(test)
test_scroll_focus_visual_default_outline_and_content :: proc(t: ^testing.T) {
	rt := new_runtime(Rect{0, 0, 320, 120})
	defer destroy_runtime(&rt)
	owner := scroll_focus_test_render(&rt, use_default=true)
	testing.expect(t, owner != 0 && focus_traverse(&rt, .Next) == owner,
		"the default scroll region must participate in keyboard traversal")
	_ = scroll_focus_test_render(&rt, use_default=true)
	testing.expect(t, scroll_focus_test_outline_count(&rt, owner) == 4,
		"omitting focus_visual must preserve the default four-edge focus outline")
	testing.expect(t, !rt.scroll_focus_visuals_initialized && rt.scroll_focus_visuals == nil && rt.pending_scroll_focus_visuals == nil,
		"ordinary scroll regions must not allocate opt-in presentation storage")

	content_owner := scroll_focus_test_render(&rt, .Content)
	testing.expect(t, content_owner == owner && focused_node(&rt) == owner && rt.nodes[owner].focusable,
		"Content must preserve the keyed owner and its keyboard focusability")
	testing.expect(t, scroll_focus_test_outline_count(&rt, owner) == 0 && len(rt.nodes[owner].paint) == 0,
		"Content must suppress the generic outline, including its rectangular paint commands")
	content_keys := [2]string{"scroll-focus-line", "scroll-focus-caret"}
	for key in content_keys {
		id, found := node_by_key(&rt, key_string(key), .Container)
		testing.expect(t, found && len(rt.nodes[id].paint) == 1,
			"caller-owned active-line and caret visuals must continue painting")
		in_display := false
		for command in rt.display { if command.owner == id { in_display = true } }
		testing.expect(t, in_display, "caller focus visuals must remain in the composed display list")
	}
	testing.expect(t, focus_traverse(&rt, .Previous) == owner,
		"Content must remain eligible for keyboard traversal")
}

@(test)
test_scroll_focus_visual_is_scoped_to_owner :: proc(t: ^testing.T) {
	rt := new_runtime(Rect{0, 0, 320, 180})
	defer destroy_runtime(&rt)
	ui, build := begin_frame(&rt)
	if !build { testing.expect(t, false, "the mixed-policy fixture must build"); return }
	container_begin(&ui, .Root, key=key_string("mixed-scroll-focus-root"),
		style=layout_style(.Column, width=320, height=180))
	scroll_focus_test_describe(&ui, .Content, false, false)
	list := virtual_list_begin(&ui, 0, 24, key=key_string("default-scroll-focus-list"),
		style=layout_style(width=240, height=72), focusable=true)
	virtual_list_end(&ui, list)
	container_end(&ui)
	end_frame(&ui)
	content, _ := node_by_key(&rt, key_string("scroll-focus-owner"), .Scroll_Region)
	testing.expect(t, focus_traverse(&rt, .Next) == content, "the Content owner must remain in traversal order")
	update_paint(&rt)
	testing.expect(t, scroll_focus_test_outline_count(&rt, content) == 0, "the opted-in owner must suppress its outline")
	testing.expect(t, focus_traverse(&rt, .Next) == list.scroll.id, "the default list must remain in traversal order")
	update_paint(&rt)
	testing.expect(t, scroll_focus_test_outline_count(&rt, list.scroll.id) == 4,
		"opting one region into Content must not suppress a separate default list's focus outline")
}

@(test)
test_scroll_focus_visual_changes_only_paint :: proc(t: ^testing.T) {
	rt := new_runtime(Rect{0, 0, 320, 120})
	defer destroy_runtime(&rt)
	owner := scroll_focus_test_render(&rt, use_default=true)
	_ = focus(&rt, owner)
	_ = scroll_focus_test_render(&rt, use_default=true)
	node := rt.nodes[owner]
	description_before, layout_before := node.description_hash, node.layout_hash
	measure_before := rt.measure_states[owner].input_revision
	bounds_before := node.bounds

	visuals := [2]Scroll_Focus_Visual{.Content, .Outline}
	for visual in visuals {
		before := rt.stats
		_ = scroll_focus_test_render(&rt, visual, use_default=visual == .Outline)
		testing.expect(t, rt.stats.paint_updates == before.paint_updates+1 &&
			rt.stats.paint_nodes_visited == before.paint_nodes_visited+1,
			"each policy transition must rebuild only the scroll owner's paint")
		testing.expect(t, rt.stats.layout_nodes_visited == before.layout_nodes_visited &&
			rt.stats.layout_updates == before.layout_updates &&
			rt.stats.measure_nodes_examined == before.measure_nodes_examined &&
			rt.stats.measure_nodes_executed == before.measure_nodes_executed,
			"changing only focus_visual must not schedule measurement or layout")
		testing.expect(t, node.description_hash == description_before && node.layout_hash == layout_before &&
			rt.measure_states[owner].input_revision == measure_before && node.bounds == bounds_before,
			"the policy belongs only to paint dependencies, with stable description and layout products")
		expected := 0 if visual == .Content else 4
		testing.expect(t, scroll_focus_test_outline_count(&rt, owner) == expected,
			"changing or omitting the option must immediately update the retained focus outline")
		stable := rt.stats
		_ = scroll_focus_test_render(&rt, visual, use_default=visual == .Outline)
		testing.expect(t, rt.stats.paint_updates == stable.paint_updates &&
			rt.stats.layout_nodes_visited == stable.layout_nodes_visited,
			"an unchanged policy must reuse its paint without layout work")
	}
}

scroll_auto_extent_test_render :: proc(rt: ^Runtime, rows: int) -> Node_ID {
	invalidate_root(rt, "auto scroll extent fixture")
	ui, build := begin_frame(rt)
	if !build { return 0 }
	container_begin(&ui, .Root, key=key_string("auto-scroll-root"),
		style=layout_style(.Column, width=320, height=160))
	region := scroll_region_begin(
		&ui,
		key=key_string("auto-scroll-region"),
		viewport_height=100,
		content_height_auto=true,
		line_height=20,
		style=layout_style(.Column, width=200, height=100),
		label="Measured content scroll region",
		axes=.Vertical,
		focusable=true,
	)
	for row in 0..<rows {
		_ = text(&ui, "Measured row", key=key_u64(u64(row+1)),
			style=layout_style(height=20))
	}
	scroll_region_end(&ui)
	container_end(&ui)
	end_frame(&ui)
	return region.id
}

scroll_nested_test_render :: proc(rt: ^Runtime) -> (outer, inner: Node_ID) {
	invalidate_root(rt, "nested scroll chaining fixture")
	ui, build := begin_frame(rt)
	if !build { return }
	container_begin(&ui, .Root, key=key_string("nested-scroll-root"),
		style=layout_style(.Column, width=320, height=220))
	outer_handle := scroll_region_begin(&ui, key=key_string("nested-scroll-outer"),
		viewport_height=180, content_height=600, line_height=20,
		style=layout_style(.Column, width=300, height=180, clip=true),
		axes=.Vertical)
	outer = outer_handle.id
	inner_handle := scroll_region_begin(&ui, key=key_string("nested-scroll-inner"),
		viewport_height=60, content_height=200, line_height=24,
		style=layout_style(.Column, width=240, height=60, clip=true),
		axes=.Vertical)
	inner = inner_handle.id
	scroll_region_end(&ui)
	text(&ui, "Remaining outer page content", key=key_string("nested-scroll-tail"),
		style=layout_style(height=500))
	scroll_region_end(&ui)
	container_end(&ui)
	end_frame(&ui)
	return
}

@(test)
test_scroll_wheel_chains_from_nested_edges :: proc(t: ^testing.T) {
	rt := new_runtime(Rect{0, 0, 320, 220})
	defer destroy_runtime(&rt)
	outer, inner := scroll_nested_test_render(&rt)
	if !testing.expect(t, outer != 0 && inner != 0,
		"both nested and containing scroll regions should be retained") { return }
	inner_node := rt.nodes[inner]
	x, y := inner_node.bounds.x+20, inner_node.bounds.y+20
	if !testing.expect(t, scroll_region_hit_test(&rt, x, y) == inner,
		"wheel input over nested content should initially target the deepest region") { return }

	inner_max := maxf(inner_node.scroll_content_height-inner_node.scroll_viewport_height, 0)
	_ = scroll_region_set_offset(&rt, inner, inner_max)
	handled := process_scroll(&rt, Scroll_Event{delta_y=-1, x=x, y=y})
	if !testing.expect(t, handled && scroll_region_offset(&rt, inner) == inner_max &&
		scroll_region_offset(&rt, outer) == 20,
		"at the nested region's end, the remaining wheel motion should scroll its containing page") { return }

	_ = scroll_region_set_offset(&rt, outer, 0)
	_ = scroll_region_set_offset(&rt, inner, inner_max-12)
	_ = process_scroll(&rt, Scroll_Event{delta_y=-1, x=x, y=y})
	if !testing.expect(t, scroll_region_offset(&rt, inner) == inner_max &&
		scroll_region_offset(&rt, outer) == 10,
		"partial motion at the nested edge should be split proportionally between child and parent") { return }

	_ = scroll_region_set_offset(&rt, outer, 20)
	_ = scroll_region_set_offset(&rt, inner, 0)
	_ = process_scroll(&rt, Scroll_Event{delta_y=1, x=x, y=y})
	testing.expect(t, scroll_region_offset(&rt, inner) == 0 && scroll_region_offset(&rt, outer) == 0,
		"reverse wheel motion at the nested start should return the containing page to its start")
}

@(test)
test_scroll_fractional_deltas_accumulate_at_a_fixed_nested_pointer :: proc(t: ^testing.T) {
	rt := new_runtime(Rect{0, 0, 320, 220})
	defer destroy_runtime(&rt)
	_, inner := scroll_nested_test_render(&rt)
	if !testing.expect(t, inner != 0, "the nested scroll region should be retained") { return }
	node := rt.nodes[inner]
	x, y := node.bounds.x+20, node.bounds.y+20
	initial_offset := node.scroll_offset_y

	for _ in 0..<10 {
		if !testing.expect(t, process_scroll(&rt, Scroll_Event{
			delta_y=-0.01,
			ticks_y=0,
			x=x,
			y=y,
		}), "each precise fractional scroll event should be consumed by the nested region") { return }
	}

	expected_delta := 10*0.01*node.scroll_line_height
	actual_delta := scroll_region_offset(&rt, inner)-initial_offset
	testing.expect(t,
		abs(actual_delta-expected_delta) < 0.001 && scroll_region_hit_test(&rt, x, y) == inner,
		"subtick motion should accumulate without rounding, while a fixed pointer remains owned by the same nested viewport as its content moves")
}

@(test)
test_scroll_region_measures_realized_content_and_keeps_input :: proc(t: ^testing.T) {
	rt := new_runtime(Rect{0, 0, 320, 160})
	defer destroy_runtime(&rt)
	region_id := scroll_auto_extent_test_render(&rt, 12)
	if !testing.expect(t, region_id != 0, "the measured scroll region should be described") { return }
	node := rt.nodes[region_id]
	testing.expect(t,
		node.scroll_content_height_auto && node.scroll_content_height >= 240 &&
		node.scrollbar_vertical_visible && node.scrollbar_vertical_thumb.h > 0,
		"the runtime should derive the full content extent and a usable scrollbar thumb")
	if !testing.expect(t, focus(&rt, region_id), "the explicitly focusable scroll region should accept keyboard focus") { return }
	_ = application_route_focused_control_key(&rt, .Down)
	if !testing.expect(t, scroll_region_offset(&rt, region_id) == 20,
		"Arrow Down should advance a focused region by its configured line height") { return }
	_ = application_route_focused_control_key(&rt, .Page_Down)
	if !testing.expect(t, scroll_region_offset(&rt, region_id) == 120,
		"Page Down should advance a focused region by one viewport") { return }
	_ = application_route_focused_control_key(&rt, .End)
	if !testing.expect(t, scroll_region_offset(&rt, region_id) == 140,
		"End should reach the final content row") { return }
	_ = application_route_focused_control_key(&rt, .Home)
	if !testing.expect(t, scroll_region_offset(&rt, region_id) == 0,
		"Home should return a focused region to its first row") { return }
	viewport := node.scroll_viewport_bounds
	handled := process_scroll(&rt, Scroll_Event{
		delta_y=-1,
		x=viewport.x+viewport.w*0.5,
		y=viewport.y+viewport.h*0.5,
	})
	testing.expect(t, handled && scroll_region_offset(&rt, region_id) > 0,
		"wheel input should advance the measured scroll region")

	node = rt.nodes[region_id]
	thumb := node.scrollbar_vertical_thumb
	track := node.scrollbar_vertical_track
	_ = process_pointer(&rt, Pointer_Event{
		kind=.Down, x=thumb.x+thumb.w*0.5, y=thumb.y+thumb.h*0.5,
		button=POINTER_BUTTON_PRIMARY,
	})
	_ = process_pointer(&rt, Pointer_Event{
		kind=.Move, x=thumb.x+thumb.w*0.5, y=track.y+track.h-1,
	})
	testing.expect(t,
		rt.scrollbar_drag_node == region_id &&
		scroll_region_offset(&rt, region_id) >= node.scroll_content_height-node.scroll_viewport_height-1,
		"dragging the measured thumb should reach the final content rows")
	_ = process_pointer(&rt, Pointer_Event{
		kind=.Up, x=thumb.x+thumb.w*0.5, y=track.y+track.h-1,
		button=POINTER_BUTTON_PRIMARY,
	})

	_ = scroll_auto_extent_test_render(&rt, 16)
	node = rt.nodes[region_id]
	testing.expect(t, node.scroll_content_height >= 320 &&
		scroll_region_offset(&rt, region_id) <= node.scroll_content_height-node.scroll_viewport_height,
		"a re-described scroll region should update its extent and clamp retained offset safely")
}

@(test)
test_scroll_region_offset_moves_retained_children :: proc(t: ^testing.T) {
	rt := new_runtime(Rect{0, 0, 320, 160})
	defer destroy_runtime(&rt)
	region := scroll_auto_extent_test_render(&rt, 12)
	first_id, found := node_by_key(&rt, key_u64(1), .Text)
	if !testing.expect(t, region != 0 && found,
		"the scroll region and its first retained child should be present") { return }
	first_y := rt.nodes[first_id].bounds.y
	viewport := rt.nodes[region].scroll_viewport_bounds
	if !testing.expect(t, process_scroll(&rt, Scroll_Event{
		delta_y=-1,
		x=viewport.x+viewport.w*0.5,
		y=viewport.y+viewport.h*0.5,
	}), "wheel input over the scroll region should be consumed") { return }
	_ = scroll_auto_extent_test_render(&rt, 12)
	first := rt.nodes[first_id]
	owner := rt.nodes[region]
	testing.expect(t, first.bounds.y == first_y-20,
		"wheel input should translate ordinary scroll-region content by its retained offset")
	testing.expect(t, first.clip.y == viewport.y && first.clip.h == viewport.h,
		"translated scroll-region content should remain clipped to the viewport")
	if !testing.expect(t, owner.scroll_offset_y > 0,
		"the retained scroll offset should survive a description rebuild") { return }
	thumb := owner.scrollbar_vertical_thumb
	track := owner.scrollbar_vertical_track
	_ = process_pointer(&rt, Pointer_Event{
		kind=.Down, x=thumb.x+thumb.w*0.5, y=thumb.y+thumb.h*0.5,
		button=POINTER_BUTTON_PRIMARY,
	})
	_ = process_pointer(&rt, Pointer_Event{
		kind=.Move, x=thumb.x+thumb.w*0.5, y=track.y+track.h-1,
	})
	_ = process_pointer(&rt, Pointer_Event{
		kind=.Up, x=thumb.x+thumb.w*0.5, y=track.y+track.h-1,
		button=POINTER_BUTTON_PRIMARY,
	})
	_ = scroll_auto_extent_test_render(&rt, 12)
	owner = rt.nodes[region]
	first = rt.nodes[first_id]
	testing.expect(t, owner.scroll_offset_y >= owner.scroll_content_height-owner.scroll_viewport_height-1 &&
		first.bounds.y <= first_y-(owner.scroll_content_height-owner.scroll_viewport_height)+1,
		"dragging the scrollbar thumb should move the ordinary scroll-region content to its end")
}

@(test)
test_scroll_focus_visual_preserves_semantic_focus_and_text_input :: proc(t: ^testing.T) {
	rt := new_runtime(Rect{0, 0, 320, 120})
	defer destroy_runtime(&rt)
	owner := scroll_focus_test_render(&rt, .Content)
	_ = focus(&rt, owner)
	_ = semantic_focus_set(&rt, SCROLL_FOCUS_TEST_ENTITY, owner)
	area := Text_Input_Area{rect=Rect{12, 8, 2, 16}, cursor_x=1}
	testing.expect(t, text_input_target_area_set(&rt, owner, area), "the focused editor must accept its IME caret anchor")
	_ = scroll_focus_test_render(&rt, .Content)
	logical_before := semantic_focus_state(&rt)
	selected_before := rt.selected
	before := semantic_snapshot(&rt)
	defer semantic_snapshot_destroy(&before)
	testing.expect(t, before.keyboard_focus == semantic_visual_id(owner) && logical_before.owner == owner &&
		logical_before.id == SCROLL_FOCUS_TEST_ENTITY && logical_before.realized_node == 0,
		"Content must publish accessibility focus while retaining an unrealized logical focus entity")

	visuals := [2]Scroll_Focus_Visual{.Outline, .Content}
	for visual in visuals {
		_ = scroll_focus_test_render(&rt, visual)
		after := semantic_snapshot(&rt)
		testing.expect(t, after.revision == before.revision && after.keyboard_focus == before.keyboard_focus &&
			len(after.nodes) == len(before.nodes),
			"a visual policy transition must not publish an accessibility change")
		if len(after.nodes) == len(before.nodes) {
			for semantic_node, index in after.nodes {
				testing.expect(t, semantic_node_equal(semantic_node, before.nodes[index]),
					"accessible roles, actions, values, geometry, and focus must remain unchanged")
			}
		}
		semantic_snapshot_destroy(&after)
		testing.expect(t, semantic_focus_state(&rt) == logical_before && focused_node(&rt) == owner && rt.selected == selected_before,
			"visual policy changes must preserve logical focus, keyboard focus, and selection")
		actual_area, area_ok := text_input_area(&rt, owner)
		testing.expect(t, text_input_target_is_active(&rt, owner) && !text_input_target_is_suspended(&rt, owner) &&
			area_ok && actual_area == area,
			"native text-input eligibility and IME candidate geometry must survive policy transitions")
	}

	_ = scroll_focus_test_render(&rt, .Content, realize_semantic=true)
	line, _ := node_by_key(&rt, key_string("scroll-focus-line"), .Container)
	testing.expect(t, semantic_focus_state(&rt).realized_node == line && rt.nodes[line].semantic_active,
		"Content must allow the logical focus entity to reconnect to a realized descendant")
	_ = scroll_focus_test_render(&rt, .Content)
	testing.expect(t, semantic_focus_state(&rt) == logical_before && scroll_focus_test_outline_count(&rt, owner) == 0,
		"losing a semantic realization must preserve logical focus without adding an owner fallback outline in Content")
}

@(test)
test_scroll_focus_visual_reuse_retirement_and_storage_lifetime :: proc(t: ^testing.T) {
	tracking: mem.Tracking_Allocator
	mem.tracking_allocator_init(&tracking, context.allocator)
	defer mem.tracking_allocator_destroy(&tracking)
	rt := new_runtime(Rect{0, 0, 320, 120}, Runtime_Config{persistent_allocator=mem.tracking_allocator(&tracking)})
	runtime_alive := true
	defer { if runtime_alive { destroy_runtime(&rt) } }
	owner := scroll_focus_test_render(&rt, .Content, cache_revision=1)
	_ = focus(&rt, owner)
	before := rt.stats.retained_subtrees_reused
	_ = scroll_focus_test_render(&rt, use_default=true, cache_revision=1)
	testing.expect(t, rt.stats.retained_subtrees_reused == before+1 && rt.scroll_focus_visuals[owner] == .Content &&
		focused_node(&rt) == owner && scroll_focus_test_outline_count(&rt, owner) == 0,
		"a cached subtree must retain Content when its scroll owner is not re-described")

	// Force a retained-only repaint after pending declarations have been cleared.
	invalidate_interaction_paint(&rt, owner, "test retained Content repaint")
	update_paint(&rt)
	testing.expect(t, scroll_focus_test_outline_count(&rt, owner) == 0,
		"paint must read the retained policy rather than transient pending declarations")
	_ = scroll_focus_test_render(&rt, use_default=true, cache_revision=2)
	testing.expect(t, scroll_focus_test_outline_count(&rt, owner) == 4 && owner not_in rt.scroll_focus_visuals,
		"an explicit cached-region rebuild omitting the option must remove stale Content state")
	_ = scroll_focus_test_render(&rt, .Content, cache_revision=3)
	_ = scroll_focus_test_render(&rt, include_owner=false, cache_revision=4)
	testing.expect(t, owner not_in rt.nodes && owner not_in rt.scroll_focus_visuals,
		"retiring a scroll owner must remove its presentation sidecar entry")
	owner_again := scroll_focus_test_render(&rt, use_default=true, cache_revision=5)
	testing.expect(t, owner_again == owner && focus(&rt, owner_again), "the same keyed owner must be recreatable")
	_ = scroll_focus_test_render(&rt, use_default=true, cache_revision=5)
	testing.expect(t, scroll_focus_test_outline_count(&rt, owner_again) == 4,
		"a recreated default region must not inherit its retired Content policy")

	destroy_runtime(&rt)
	runtime_alive = false
	testing.expect(t, len(tracking.allocation_map) == 0,
		"runtime destruction must release both pending and retained scroll presentation storage")
}
