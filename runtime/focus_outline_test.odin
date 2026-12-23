#+build !js
package alicorn

import "core:testing"

// A focused scroll region's outline stays visible above its own content.

@(private="file")
FILL :: Color{0.8, 0.1, 0.1, 1}

@(private="file")
Scene :: enum { Edge_To_Edge, Nested, Virtual, Rounded, Modal }

@(private="file")
describe :: proc(rt: ^Runtime, scene: Scene) {
	invalidate_root(rt, "focus outline fixture")
	ui, build := begin_frame(rt)
	if !build { return }
	rows :: proc(ui: ^UI) {
		for index in 0..<6 {
			container_begin(ui, .Container, key=key_u64(u64(index)), style=layout_style(.Column, width=-1, height=30), color=FILL)
			container_end(ui)
		}
	}
	container_begin(&ui, .Root, key="outline-root", style=layout_style(.Column, width=200, height=200, padding=10))
	switch scene {
	case .Edge_To_Edge, .Modal:
		_ = scroll_region_begin(&ui, key="outer", style=layout_style(.Column, width=160, height=90),
			content_height=180, scrollbars=.Hidden, focusable=true)
		rows(&ui)
		scroll_region_end(&ui)
	case .Nested:
		_ = scroll_region_begin(&ui, key="outer", style=layout_style(.Column, width=160, height=120),
			content_height=180, scrollbars=.Hidden, focusable=true)
		_ = scroll_region_begin(&ui, key="inner", style=layout_style(.Column, width=-1, height=60),
			content_height=180, scrollbars=.Hidden, focusable=true)
		rows(&ui)
		scroll_region_end(&ui)
		rows(&ui)
		scroll_region_end(&ui)
	case .Virtual:
		list := virtual_list_begin(&ui, 1000, 30, key="outer", style=layout_style(.Column, width=160, height=90),
			scrollbars=.Hidden, focusable=true)
		for index in list.first..<list.last {
			container_begin(&ui, .Container, key=key_u64(u64(index)), style=layout_style(.Column, width=-1, height=30), color=FILL)
			container_end(&ui)
		}
		virtual_list_end(&ui, list)
	case .Rounded:
		surface := surface_begin(&ui, surface_core_color_role(.Surface), key="outer",
			style=layout_style(.Column, width=160, height=90, clip=true), shape=surface_shape_rounded_corners({16, 16, 16, 16}))
		surface_scroll_enable(&ui, surface, .Vertical)
		rows(&ui)
		surface_end(&ui)
	}
	// A focusable control inside the region and one beside it.
	_, _ = button_begin(&ui, "after", key="after", style=layout_style(.Column, width=80, height=20))
	button_end(&ui)
	container_end(&ui)
	if scene == .Modal {
		overlay := modal_overlay_begin(&ui, key_string("outline-overlay"), style=layout_style(.Column, width=-1, height=-1))
		modal_overlay_end(&ui)
		_ = overlay
	}
	end_frame(&ui)
}

@(private="file")
render :: proc(rt: ^Runtime, scene: Scene) {
	// Twice, so a list measures its viewport before rows are checked.
	describe(rt, scene)
	describe(rt, scene)
}

@(private="file")
region :: proc(rt: ^Runtime, key: string) -> Node_ID {
	id, _ := node_by_key(rt, key_string(key), .Scroll_Region)
	return id
}

@(private="file")
focus_keyboard :: proc(rt: ^Runtime, scene: Scene, id: Node_ID) {
	_ = focus(rt, id)
	focus_indicator_set(rt, true)
	render(rt, scene)
}

@(private="file")
is_outline :: proc(rt: ^Runtime, command: Paint_Command, owner: Node_ID) -> bool {
	if command.owner != owner { return false }
	focus_color := style_environment_color(rt, rt.nodes[owner].style_environment, .Focus)
	if surface, ok := command.payload.(Surface_Paint); ok && surface.stroke.width > 0 && surface.stroke.color == focus_color { return true }
	color, ok := paint_surface_color(command)
	return ok && color == focus_color
}

@(private="file")
outline_range :: proc(rt: ^Runtime, owner: Node_ID) -> (first, count: int) {
	first = -1
	for command, index in rt.display {
		if !is_outline(rt, command, owner) { continue }
		if first < 0 { first = index }
		count += 1
	}
	return
}

@(private="file")
last_descendant_command :: proc(rt: ^Runtime, owner: Node_ID) -> int {
	last := -1
	for command, index in rt.display {
		if command.owner != owner && node_is_within(rt, command.owner, owner) { last = index }
	}
	return last
}

// The colour a flat rasterization of the rectangle commands leaves at a point.
@(private="file")
pixel :: proc(rt: ^Runtime, x, y: f32) -> (result: Color) {
	for command in rt.display {
		color, ok := paint_surface_color(command)
		if !ok || color.a == 0 { continue }
		if rect_contains(command.bounds, x, y) && rect_contains(command.clip, x, y) { result = color }
	}
	return
}

@(private="file")
expect_above_content :: proc(t: ^testing.T, rt: ^Runtime, owner: Node_ID, loc := #caller_location) {
	first, count := outline_range(rt, owner)
	testing.expect_value(t, count, 4, loc=loc)
	testing.expect(t, first > last_descendant_command(rt, owner), "the outline should paint after the region's content", loc=loc)
	bounds := rt.nodes[owner].bounds
	focus_color := style_environment_color(rt, rt.nodes[owner].style_environment, .Focus)
	middle := [4][2]f32{
		{bounds.x+bounds.w/2, bounds.y+0.5}, {bounds.x+bounds.w/2, bounds.y+bounds.h-0.5},
		{bounds.x+0.5, bounds.y+bounds.h/2}, {bounds.x+bounds.w-0.5, bounds.y+bounds.h/2},
	}
	for point in middle {
		testing.expect(t, pixel(rt, point.x, point.y) == focus_color, "every edge should be visible over opaque content", loc=loc)
	}
}

@(test)
test_focus_outline_paints_above_opaque_content :: proc(t: ^testing.T) {
	for scene in ([]Scene{.Edge_To_Edge, .Virtual}) {
		rt := new_runtime({0, 0, 200, 200})
		defer destroy_runtime(&rt)
		render(&rt, scene)
		owner := region(&rt, "outer") if scene == .Edge_To_Edge else Node_ID(0)
		if scene == .Virtual {
			for id in rt.order { if rt.nodes[id].kind == .Scroll_Region { owner = id } }
		}
		focus_keyboard(&rt, scene, owner)
		expect_above_content(t, &rt, owner)
		// Scrolling realizes different rows; the outline stays on top.
		_ = scroll_region_set_offset(&rt, owner, 45)
		render(&rt, scene)
		expect_above_content(t, &rt, owner)
	}
}

@(test)
test_focus_outline_nests_and_follows_focus :: proc(t: ^testing.T) {
	rt := new_runtime({0, 0, 200, 200})
	defer destroy_runtime(&rt)
	render(&rt, .Nested)
	outer, inner := region(&rt, "outer"), region(&rt, "inner")

	focus_keyboard(&rt, .Nested, inner)
	expect_above_content(t, &rt, inner)
	_, outer_count := outline_range(&rt, outer)
	testing.expect_value(t, outer_count, 0)

	focus_keyboard(&rt, .Nested, outer)
	expect_above_content(t, &rt, outer)
	_, inner_count := outline_range(&rt, inner)
	testing.expect_value(t, inner_count, 0)

	// A focused descendant shows its own indicator, not its container's.
	after, _ := node_by_key(&rt, key_string("after"), .Button)
	focus_keyboard(&rt, .Nested, after)
	_, outer_count = outline_range(&rt, outer)
	testing.expect_value(t, outer_count, 0)
}

@(test)
test_focus_outline_rises_only_for_keyboard_focus :: proc(t: ^testing.T) {
	rt := new_runtime({0, 0, 200, 200})
	defer destroy_runtime(&rt)
	render(&rt, .Edge_To_Edge)
	owner := region(&rt, "outer")
	focus_keyboard(&rt, .Edge_To_Edge, owner)
	// A pointer press hides the indicator without moving focus. The outline then
	// stays in the region's background, as it did before.
	focus_indicator_set(&rt, false)
	render(&rt, .Edge_To_Edge)
	first, count := outline_range(&rt, owner)
	testing.expect_value(t, count, 4)
	testing.expect(t, first+count <= last_descendant_command(&rt, owner), "content should paint over a pointer-focused outline")
	focus_indicator_set(&rt, true)
	render(&rt, .Edge_To_Edge)
	expect_above_content(t, &rt, owner)
}

@(test)
test_focus_outline_follows_a_rounded_region :: proc(t: ^testing.T) {
	rt := new_runtime({0, 0, 200, 200})
	defer destroy_runtime(&rt)
	render(&rt, .Rounded)
	owner := region(&rt, "outer")
	focus_keyboard(&rt, .Rounded, owner)
	first, count := outline_range(&rt, owner)
	if !testing.expect_value(t, count, 1) { return }
	testing.expect(t, first > last_descendant_command(&rt, owner))
	surface := rt.display[first].payload.(Surface_Paint)
	testing.expect_value(t, surface.shape.kind, Surface_Shape_Kind.Rounded_Rectangle_Per_Corner)
	testing.expect_value(t, rt.display[first].stroke_placement, Paint_Stroke_Placement.Inside)
}

@(test)
test_modal_overlay_covers_a_focused_region :: proc(t: ^testing.T) {
	rt := new_runtime({0, 0, 200, 200})
	defer destroy_runtime(&rt)
	render(&rt, .Edge_To_Edge)
	owner := region(&rt, "outer")
	focus_keyboard(&rt, .Edge_To_Edge, owner)
	render(&rt, .Modal)
	first, count := outline_range(&rt, owner)
	overlay_first := -1
	for command, index in rt.display {
		if rt.nodes[command.owner].kind == .Modal_Overlay { overlay_first = index; break }
	}
	testing.expect(t, overlay_first >= 0 && (count == 0 || first+count <= overlay_first),
		"the overlay should cover the region's outline")
}

@(test)
test_focus_outline_paints_above_a_buttons_children :: proc(t: ^testing.T) {
	rt := new_runtime({0, 0, 200, 200})
	defer destroy_runtime(&rt)
	card, after: Node_ID
	build :: proc(rt: ^Runtime) -> (card, after: Node_ID) {
		invalidate_root(rt, "button children fixture")
		ui, _ := begin_frame(rt)
		container_begin(&ui, .Root, key="root", style=layout_style(.Column, width=200, height=200, gap=4))
		card, _ = button_begin(&ui, "card", key="card", style=layout_style(.Column, width=100, height=40))
		container_begin(&ui, .Container, key="fill", style=layout_style(.Column, width=100, height=40), color=FILL)
		container_end(&ui)
		button_end(&ui)
		after, _ = button_begin(&ui, "after", key="after", style=layout_style(.Column, width=100, height=20))
		button_end(&ui)
		container_end(&ui)
		end_frame(&ui)
		return
	}
	card, after = build(&rt)
	_ = focus(&rt, card)
	focus_indicator_set(&rt, true)
	build(&rt)
	build(&rt)
	expect_above_content_of(t, &rt, card)

	// Moving focus away, and back by retained repaint, leaves no stale copy.
	_ = focus(&rt, after)
	update_paint(&rt)
	build(&rt)
	for command in rt.display { testing.expect(t, !is_outline(&rt, command, card), "the old outline should be gone") }
	_ = focus(&rt, card)
	update_paint(&rt)
	build(&rt)
	expect_above_content_of(t, &rt, card)
}

@(private="file")
expect_above_content_of :: proc(t: ^testing.T, rt: ^Runtime, owner: Node_ID, loc := #caller_location) {
	last_outline := -1
	for command, index in rt.display { if is_outline(rt, command, owner) { last_outline = index } }
	testing.expect(t, last_outline > last_descendant_command(rt, owner), "the outline should paint after the button's children", loc=loc)
	bounds := rt.nodes[owner].bounds
	testing.expect(t, pixel(rt, bounds.x+bounds.w/2, bounds.y+0.5) == style_environment_color(rt, rt.nodes[owner].style_environment, .Focus),
		"the outline should be visible over an opaque child", loc=loc)
}
