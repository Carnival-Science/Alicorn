#+build !js
package ui

import "core:strings"
import "core:testing"
import alicorn "alicorn:runtime"

// ui composition beyond rows, columns and panels (ported from Scratchpad's
// frontend): each wrapper opens the same retained nodes as the runtime call it
// names, and each end follows the explicit-scope misuse rules.

composition_frame_begin :: proc(rt: ^alicorn.Runtime) -> (ctx: UI, ok: bool) {
	alicorn.invalidate_root(rt, "composition fixture")
	built: bool
	ctx, built = alicorn.begin_frame(rt)
	if !built { return }
	return ctx, alicorn.container_begin(&ctx, .Root, label="composition-root", key="composition-root",
		style=alicorn.layout_style(.Column)) != 0
}

composition_frame_end :: proc(ctx: ^UI) {
	alicorn.container_end(ctx)
	alicorn.end_frame(ctx)
}

composition_parent :: proc(rt: ^alicorn.Runtime, key: UI_Key, kind: alicorn.Node_Kind) -> (node, parent: alicorn.Node_ID) {
	node, _ = alicorn.node_by_key(rt, key, kind)
	info, _ := alicorn.node_info(rt, node)
	return node, info.parent
}

@(test)
test_composition_containers_surfaces_and_splits_own_their_children :: proc(t: ^testing.T) {
	rt := alicorn.new_runtime(alicorn.Rect{0, 0, 640, 480})
	defer alicorn.destroy_runtime(&rt)
	ctx, ok := composition_frame_begin(&rt)
	if !testing.expect(t, ok) { return }
	{
		layout_scope, opened := layout_begin(&ctx, layout_style(.Row, height=40, gap=4), key="layout")
		if testing.expect(t, opened) { _ = text(&ctx, "in layout", key="layout-child") }
		layout_end(&ctx, layout_scope)

		panel_scope, surfaced := surface_begin(&ctx, layout_style(.Row, height=40), key="surface", role=Style_Color_Role.Subtle_Surface)
		if testing.expect(t, surfaced) { _ = text(&ctx, "on surface", key="surface-child") }
		surface_end(&ctx, panel_scope)

		if surface(&ctx, layout_style(.Column, height=40), key="lexical-surface") {
			_ = text(&ctx, "lexical", key="lexical-child")
		}

		split, split_ok := split_begin(&ctx, "split", .Horizontal, 200, style=layout_style(.Row, height=100))
		if testing.expect(t, split_ok) {
			if split_first(&ctx, split) { _ = text(&ctx, "left", key="left") }
			_ = split_divider(&ctx, split)
			if split_second(&ctx, split) { _ = text(&ctx, "right", key="right") }
		}
		split_end(&ctx, split)
	}
	composition_frame_end(&ctx)
	testing.expectf(t, !rt.hard_error, "balanced scopes: %s", rt.diagnostic)

	layout_node, _ := composition_parent(&rt, "layout", .Container)
	_, in_layout := composition_parent(&rt, "layout-child", .Text)
	testing.expect(t, layout_node != 0 && in_layout == layout_node, "the layout owns its child")
	root, _ := composition_parent(&rt, "composition-root", .Root)
	_, on_surface := composition_parent(&rt, "surface-child", .Text)
	_, on_lexical := composition_parent(&rt, "lexical-child", .Text)
	testing.expect(t, on_surface != 0 && on_surface != root && on_surface != layout_node, "the explicit surface owns its child")
	testing.expect(t, on_lexical != 0 && on_lexical != root && on_lexical != on_surface, "the lexical surface owns its child")
	_, left_parent := composition_parent(&rt, "left", .Text)
	_, right_parent := composition_parent(&rt, "right", .Text)
	testing.expect(t, left_parent != 0 && right_parent != 0 && left_parent != right_parent, "each split pane owns its content")
}

@(test)
test_composition_scrolling_lists_and_custom_buttons_balance :: proc(t: ^testing.T) {
	rt := alicorn.new_runtime(alicorn.Rect{0, 0, 640, 480})
	defer alicorn.destroy_runtime(&rt)
	index: Virtual_List_Height_Index
	testing.expect(t, alicorn.virtual_list_height_index_init(&index, 100, 24))
	defer alicorn.virtual_list_height_index_destroy(&index)
	ctx, ok := composition_frame_begin(&rt)
	if !testing.expect(t, ok) { return }
	{
		region, scrolling := scroll_region_begin(&ctx, layout_style(height=80, clip=true), key="region", content_height=400)
		if testing.expect(t, scrolling) { _ = text(&ctx, "scrolled", key="scrolled") }
		scroll_region_end(&ctx, region)

		list, listed := virtual_list_begin(&ctx, 100, 20, layout_style(height=80, clip=true), key="list")
		if testing.expect(t, listed) {
			testing.expect(t, list.last > list.first, "the viewport realizes rows")
			for row in list.first ..< list.last { _ = text(&ctx, "row", key=key_u64(u64(row))) }
		}
		virtual_list_end(&ctx, list)

		variable, ranged := virtual_list_variable_begin(&ctx, &index, layout_style(height=80, clip=true), key="variable")
		if testing.expect(t, ranged) {
			for row in variable.first ..< variable.last { _ = text(&ctx, "tall", key=key_pair(1, u64(row))) }
		}
		virtual_list_end(&ctx, variable)

		button, described := button_begin(&ctx, "Open recent", key="recent", presentation=.Custom, style=layout_style(.Row, height=30))
		if testing.expect(t, described) { _ = text(&ctx, "Recent workspace", key="recent-label") }
		button_end(&ctx, button)

		grid, gridded := grid_begin(&ctx, "grid", {grid_fixed(40)}, {grid_fixed(20)})
		if testing.expect(t, gridded) {
			cell := text(&ctx, "cell", key="cell")
			testing.expect(t, grid_cell(&ctx, cell, 0, 0))
		}
		grid_end(&ctx, grid)
	}
	composition_frame_end(&ctx)
	testing.expectf(t, !rt.hard_error, "balanced scopes: %s", rt.diagnostic)
	_, label_parent := composition_parent(&rt, "recent-label", .Text)
	button, _ := composition_parent(&rt, "recent", .Button)
	testing.expect(t, button != 0 && label_parent == button, "custom content belongs to the button")
}

@(test)
test_composition_wrong_or_early_end_closes_nothing :: proc(t: ^testing.T) {
	rt := alicorn.new_runtime(alicorn.Rect{0, 0, 640, 480})
	defer alicorn.destroy_runtime(&rt)
	ctx, ok := composition_frame_begin(&rt)
	if !testing.expect(t, ok) { return }
	{
		list, listed := virtual_list_begin(&ctx, 10, 20, layout_style(height=80), key="list")
		if !testing.expect(t, listed) { return }
		inner, _ := layout_begin(&ctx, layout_style(), key="inner")
		virtual_list_end(&ctx, list)
		testing.expect(t, rt.hard_error && strings.contains(rt.diagnostic, "ui.virtual_list_end"),
			"ending a list around an open child is reported")
		layout_end(&ctx, inner)
		// The list is still open and its own end closes both of its containers.
		virtual_list_end(&ctx, list)
		// A zero handle, from a begin that failed, closes nothing and says nothing.
		virtual_list_end(&ctx, {})
		split_end(&ctx, {})
		button_end(&ctx, {})
		_ = text(&ctx, "sibling", key="sibling")
	}
	composition_frame_end(&ctx)
	_, parent := composition_parent(&rt, "sibling", .Text)
	root, _ := composition_parent(&rt, "composition-root", .Root)
	testing.expect(t, parent == root, "the stacks are balanced after the rejected end")
	testing.expect(t, !strings.contains(rt.diagnostic, "unbalanced"), "nothing was left open")
}

@(test)
test_text_field_can_keep_its_label_for_accessibility_only :: proc(t: ^testing.T) {
	rt := alicorn.new_runtime(alicorn.Rect{0, 0, 640, 480})
	defer alicorn.destroy_runtime(&rt)
	buffer, buffered := text_buffer("query")
	testing.expect(t, buffered)
	defer text_buffer_destroy(&buffer)
	ctx, ok := composition_frame_begin(&rt)
	if !testing.expect(t, ok) { return }
	response := text_field(&ctx, "Search commands", &buffer, key="search", label_visible=false)
	composition_frame_end(&ctx)
	testing.expect(t, response.node != 0)
	_, labelled := alicorn.node_by_key(&rt, "search", .Text_Field)
	testing.expect(t, labelled, "the field is described")
	info, _ := alicorn.node_info(&rt, response.node)
	testing.expect(t, info.bounds.y == 0, "no label row is laid out above the field")
}

@(test)
test_composition_offset_content_split_panes_and_last_node :: proc(t: ^testing.T) {
	rt := alicorn.new_runtime(alicorn.Rect{0, 0, 640, 480})
	defer alicorn.destroy_runtime(&rt)
	ctx, ok := composition_frame_begin(&rt)
	if !testing.expect(t, ok) { return }
	described: Node_ID
	{
		content, opened := scroll_content_begin(&ctx, layout_style(.Column, height=60, clip=true), key="content", offset_y=12)
		if testing.expect(t, opened) { _ = text(&ctx, "offset", key="offset-child") }
		scroll_content_end(&ctx, content)

		if scroll_content(&ctx, layout_style(.Row, height=20), key="lexical-content") {
			_ = text(&ctx, "lexical offset", key="lexical-offset-child")
		}

		split, split_ok := split_begin(&ctx, "panes", .Horizontal, 200, style=layout_style(.Row, height=100))
		if testing.expect(t, split_ok) {
			first, first_ok := split_first_begin(&ctx, split)
			if testing.expect(t, first_ok) { _ = text(&ctx, "first", key="first-pane") }
			split_first_end(&ctx, split, first)
			_ = split_divider(&ctx, split)
			second, second_ok := split_second_begin(&ctx, split)
			if testing.expect(t, second_ok) { _ = text(&ctx, "second", key="second-pane") }
			split_second_end(&ctx, split, second)
		}
		split_end(&ctx, split)

		_ = icon_button(&ctx, "More actions", .More_Horizontal, key="more")
		described = last_node(&ctx)
		testing.expect(t, semantic_describe(&ctx, .Button, "More document actions"))
	}
	composition_frame_end(&ctx)
	testing.expectf(t, !rt.hard_error, "balanced scopes: %s", rt.diagnostic)

	button, _ := composition_parent(&rt, "more", .Button)
	testing.expect(t, button != 0 && described == button, "last_node names the control just described")
	_, offset_parent := composition_parent(&rt, "offset-child", .Text)
	content_node, _ := composition_parent(&rt, "content", .Virtual_List)
	testing.expect(t, content_node != 0 && offset_parent == content_node, "offset content owns its child")
	_, first_parent := composition_parent(&rt, "first-pane", .Text)
	_, second_parent := composition_parent(&rt, "second-pane", .Text)
	testing.expect(t, first_parent != 0 && second_parent != 0 && first_parent != second_parent, "each pane owns its content")

	snapshot := alicorn.semantic_snapshot(&rt, context.temp_allocator)
	defer alicorn.semantic_snapshot_destroy(&snapshot)
	named := false
	for node in snapshot.nodes { named = named || (node.visual_node == button && node.label == "More document actions") }
	testing.expect(t, named, "semantic_describe names the node described last")
}

@(test)
test_composition_overlays_adaptive_and_style_scopes_balance :: proc(t: ^testing.T) {
	rt := alicorn.new_runtime(alicorn.Rect{0, 0, 640, 480})
	defer alicorn.destroy_runtime(&rt)
	ctx, ok := composition_frame_begin(&rt)
	if !testing.expect(t, ok) { return }
	{
		style := style_begin(&ctx, alicorn.Style_Environment{})
		adaptive, adapting := adaptive_begin(&ctx, "adaptive", style=layout_style(.Row, height=40))
		if testing.expect(t, adapting) {
			// An adaptive region takes exactly two alternatives, widest first.
			wide, wide_ok := adaptive_alternative_begin(&ctx, "wide", "Wide", minimum_width=400)
			if testing.expect(t, wide_ok) { _ = text(&ctx, "wide", key="wide") }
			adaptive_alternative_end(&ctx, wide)
			compact, compact_ok := adaptive_alternative_begin(&ctx, "compact", "Compact")
			if testing.expect(t, compact_ok) { _ = text(&ctx, "compact", key="compact") }
			adaptive_alternative_end(&ctx, compact)
		}
		adaptive_end(&ctx, adaptive)
		choice := select(&ctx, "Theme", {{key=1, label="Warm"}, {key=2, label="Cool"}}, 1, "theme")
		testing.expect(t, !choice.changed)
		style_end(&ctx, style)
	}
	alicorn.container_end(&ctx)
	modal, shown := modal_begin(&ctx, "modal", layout_style(.Column, grow=1))
	if testing.expect(t, shown) { _ = text(&ctx, "in modal", key="modal-child") }
	modal_end(&ctx, modal)
	alicorn.end_frame(&ctx)
	testing.expectf(t, !rt.hard_error, "balanced scopes: %s", rt.diagnostic)
	_, modal_parent := composition_parent(&rt, "modal-child", .Text)
	overlay, _ := composition_parent(&rt, "modal", .Modal_Overlay)
	testing.expect(t, overlay != 0 && modal_parent == overlay, "the modal owns its content")
}

@(test)
test_text_field_reports_an_uninitialized_buffer :: proc(t: ^testing.T) {
	rt := alicorn.new_runtime(alicorn.Rect{0, 0, 640, 480})
	defer alicorn.destroy_runtime(&rt)
	buffer: Text_Buffer
	ctx, ok := composition_frame_begin(&rt)
	if !testing.expect(t, ok) { return }
	response := text_field(&ctx, "Search", &buffer, key="search", label_visible=false)
	composition_frame_end(&ctx)
	testing.expect(t, response.node == 0)
	testing.expect(t, rt.hard_error && strings.contains(rt.diagnostic, "uninitialized text buffer"), "the silent no-op is reported")
}

@(test)
test_composition_layout_paints_only_the_color_it_is_given :: proc(t: ^testing.T) {
	rt := alicorn.new_runtime(alicorn.Rect{0, 0, 640, 480})
	defer alicorn.destroy_runtime(&rt)
	ctx, ok := composition_frame_begin(&rt)
	if !testing.expect(t, ok) { return }
	tint := alicorn.Color{10, 20, 30, 255}
	if layout(&ctx, layout_style(.Row, height=20), key="plain") { _ = text(&ctx, "a", key="a") }
	if layout(&ctx, layout_style(.Row, height=20), key="tinted", color=tint) { _ = text(&ctx, "b", key="b") }
	scope, _ := layout_begin(&ctx, layout_style(.Row, height=20), key="explicit", color=tint)
	layout_end(&ctx, scope)
	if surface(&ctx, layout_style(.Row, height=20), key="themed", fill=alicorn.NO_BACKGROUND_COLOR) { _ = text(&ctx, "c", key="c") }
	composition_frame_end(&ctx)
	testing.expectf(t, !rt.hard_error, "balanced scopes: %s", rt.diagnostic)

	painted :: proc(rt: ^alicorn.Runtime, key: UI_Key) -> (color: alicorn.Color, paints: bool) {
		node, _ := composition_parent(rt, key, .Container)
		list, listed := alicorn.paint_display_list(rt)
		if !listed { return }
		for command in list.commands {
			if command.owner != node { continue }
			if surface, is_surface := command.payload.(alicorn.Surface_Paint); is_surface { return surface.fill, true }
		}
		return
	}
	_, plain := painted(&rt, "plain")
	testing.expect(t, !plain, "a layout without a color paints nothing")
	for key in ([]string{"tinted", "explicit"}) {
		color, paints := painted(&rt, key)
		testing.expectf(t, paints && color == tint, "%s paints exactly its color, got %v %v", key, color, paints)
	}
	_, themed := painted(&rt, "themed")
	testing.expect(t, themed, "a surface with an empty fill paints its role")
}

@(test)
test_composition_scroll_content_fills_an_auto_height_region :: proc(t: ^testing.T) {
	rt := alicorn.new_runtime(alicorn.Rect{0, 0, 320, 100})
	defer alicorn.destroy_runtime(&rt)
	ctx, ok := composition_frame_begin(&rt)
	if !testing.expect(t, ok) { return }
	region_id: Node_ID
	region, opened := scroll_region_begin(&ctx, key="region", content_height_auto=true,
		style=layout_style(.Column, grow=1, clip=true), axes=.Vertical, scrollbars=.Hidden)
	if testing.expect(t, opened) {
		region_id = region.id
		if scroll_content(&ctx, layout_style(.Column, height=alicorn.LAYOUT_SIZE_FIT_CONTENT, clip=true), key="rows", offset_y=region.offset_y) {
			for i in 0..<10 {
				_ = layout(&ctx, layout_style(.Row, height=30), key=alicorn.key_u64(u64(i+1)))
			}
		}
	}
	scroll_region_end(&ctx, region)
	composition_frame_end(&ctx)
	state := alicorn.scroll_region_state(&rt, region_id)
	testing.expectf(t, state.content_height == 300, "ten 30px rows make the extent: %.1f", state.content_height)
}
