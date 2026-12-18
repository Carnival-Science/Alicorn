#+build !js
package ui

import "core:testing"
import "core:math"
import "core:strings"
import alicorn "alicorn:runtime"
import odin_runtime "base:runtime"

UI_Authoring_Test_App :: struct {
	name: ^Text_Buffer,
	enabled: bool,
	gain: f32,
	selected_icon: bool,
	static_text: Node_ID,
	decorative_text: Node_ID,
	field: Node_ID,
	checkbox_changed: bool,
	slider_changed: bool,
}

ui_authoring_test_render :: proc(app: ^UI_Authoring_Test_App, ctx: ^UI) {
	if column(ctx, key="authoring-test-column", width=320, height=240, gap=4) {
		app.static_text = text(ctx, "Accessible status")
		app.decorative_text = text(ctx, "decorative", decorative=true)
	field := text_field(ctx, "Name", app.name, key="authoring-name", height=32)
		app.field = field.node
		app.checkbox_changed = checkbox(ctx, "Enabled", &app.enabled, key="authoring-enabled", height=32)
		app.slider_changed = slider_f32(ctx, "Gain", &app.gain, 0, 1, step=0.1, key="authoring-gain", height=32)
		_ = icon(ctx, .Search, key="authoring-search")
		_ = icon_button(ctx, "Search now", .Search, key="authoring-search-button")
		if icon_button(ctx, "Selection tool", .Settings, key="authoring-selected-icon-button",
			selected=app.selected_icon) {
			app.selected_icon = !app.selected_icon
		}
	}
}

ui_authoring_test_frame :: proc(rt: ^alicorn.Runtime, app: ^UI_Authoring_Test_App) -> bool {
	ctx, build := alicorn.begin_frame(rt)
	if !build { return false }
	root := alicorn.container_begin(&ctx, .Root, key="authoring-root", style=alicorn.layout_style(.Column, width=360, height=280))
	ui_authoring_test_render(app, &ctx)
	alicorn.container_end(&ctx)
	alicorn.end_frame(&ctx)
	return root != 0
}

OVERFLOW_COLUMN_SITE :: odin_runtime.Source_Code_Location{
	file_path="overflow_column_fixture.odin",
	line=12,
	column=4,
	procedure="overflow_column_fixture",
}

overflow_column_fixture_describe :: proc(
	rt: ^alicorn.Runtime,
	mode: Overflow,
	height: f32,
	grow: f32 = 0,
	sizing: Sizing = {},
	item_count: int = 8,
	explicit: bool = false,
	with_siblings: bool = false,
) -> bool {
	alicorn.invalidate_root(rt, "overflow property fixture")
	ctx, build := alicorn.begin_frame(rt)
	if !build { return false }
	root := alicorn.container_begin(&ctx, .Root, key="overflow-root",
		style=alicorn.layout_style(.Column, width=320, height=200, gap=4))
	if with_siblings { _ = button(&ctx, "Header", key="overflow-header", height=20) }
	if explicit {
		scope, opened := column_begin(&ctx, key="overflow-owner", height=height, grow=grow, gap=4,
			overflow=mode, loc=OVERFLOW_COLUMN_SITE, label="Scrollable Content", sizing=sizing)
		if opened { overflow_column_fixture_items(&ctx, item_count) }
		column_end(&ctx, scope)
	} else {
		if column(&ctx, key="overflow-owner", height=height, grow=grow, gap=4,
			overflow=mode, loc=OVERFLOW_COLUMN_SITE, label="Scrollable Content", sizing=sizing) {
			overflow_column_fixture_items(&ctx, item_count)
		}
	}
	if with_siblings { _ = button(&ctx, "Footer", key="overflow-footer", height=20) }
	alicorn.container_end(&ctx)
	alicorn.end_frame(&ctx)
	return root != 0
}

overflow_column_fixture_items :: proc(ctx: ^UI, item_count: int) {
	for index in 0..<item_count {
		if index == 0 {
			_ = button(ctx, "Focusable item", key="overflow-focus", height=24)
		} else {
			_ = button(ctx, "Item", key=alicorn.key_u64(u64(index)), height=24)
		}
	}
}

@(test)
test_column_overflow_compatibility_and_conflicts :: proc(t: ^testing.T) {
	rt := alicorn.new_runtime(alicorn.Rect{0, 0, 320, 200})
	defer alicorn.destroy_runtime(&rt)
	ctx, build := alicorn.begin_frame(&rt)
	if !build { testing.expect(t, false, "compatibility fixture frame opens"); return }
	root := alicorn.container_begin(&ctx, .Root, key="overflow-compat-root",
		style=alicorn.layout_style(.Column, width=320, height=200, gap=4))
	if column(&ctx, key="overflow-default", height=30, loc=OVERFLOW_COLUMN_SITE) {}
	if column(&ctx, key="overflow-visible", height=30, overflow=.Visible, loc=OVERFLOW_COLUMN_SITE) {}
	if column(&ctx, key="overflow-clip", height=30, overflow=.Clip, loc=OVERFLOW_COLUMN_SITE) {}
	if column(&ctx, key="overflow-legacy-clip", height=30, clip=true, loc=OVERFLOW_COLUMN_SITE) {}
	if column(&ctx, key="overflow-redundant-clip", height=30, clip=true, overflow=.Clip, loc=OVERFLOW_COLUMN_SITE) {}
	alicorn.container_end(&ctx)
	alicorn.end_frame(&ctx)
	if !testing.expect(t, root != 0 && !rt.hard_error, "the existing defaults and nonconflicting overflow modes remain valid") { return }
	default_id, default_found := alicorn.node_by_key(&rt, "overflow-default", .Container)
	visible_id, visible_found := alicorn.node_by_key(&rt, "overflow-visible", .Container)
	clip_id, clip_found := alicorn.node_by_key(&rt, "overflow-clip", .Container)
	legacy_id, legacy_found := alicorn.node_by_key(&rt, "overflow-legacy-clip", .Container)
	redundant_id, redundant_found := alicorn.node_by_key(&rt, "overflow-redundant-clip", .Container)
	testing.expect(t, default_found && !rt.nodes[default_id].style.clip, "Default preserves the unclipped column default")
	testing.expect(t, visible_found && !rt.nodes[visible_id].style.clip, "Visible disables clipping")
	testing.expect(t, clip_found && rt.nodes[clip_id].style.clip, "Clip enables clipping")
	testing.expect(t, legacy_found && rt.nodes[legacy_id].style.clip, "legacy clip=true remains supported")
	testing.expect(t, redundant_found && rt.nodes[redundant_id].style.clip, "clip=true with overflow=Clip is harmless")

	conflict := alicorn.new_runtime(alicorn.Rect{0, 0, 320, 200})
	defer alicorn.destroy_runtime(&conflict)
	conflict_ctx, conflict_build := alicorn.begin_frame(&conflict)
	if !conflict_build { testing.expect(t, false, "conflict fixture frame opens"); return }
	alicorn.container_begin(&conflict_ctx, .Root, key="overflow-conflict-root",
		style=alicorn.layout_style(.Column, width=320, height=200))
	opened := column(&conflict_ctx, key="overflow-conflict", height=30, clip=true,
		overflow=.Visible, loc=OVERFLOW_COLUMN_SITE)
	alicorn.container_end(&conflict_ctx)
	alicorn.end_frame(&conflict_ctx)
	testing.expect(t, !opened && conflict.hard_error && strings.contains(conflict.diagnostic, "clip=true") &&
		strings.contains(conflict.diagnostic, "overflow=.Visible"),
		"the API reports its one detectable clip/overflow conflict")
}

overflow_flow_frame :: proc(rt: ^alicorn.Runtime, direction: Layout_Direction, mode: Overflow, w,h: f32, explicit := false, height: f32 = 100) -> Node_ID {
	alicorn.invalidate_root(rt, "overflow axes")
	ctx, _ := alicorn.begin_frame(rt)
	alicorn.container_begin(&ctx, .Root, key="root", style=alicorn.layout_style(.Column))
	item := proc(ctx: ^UI, w,h: f32) {
		alicorn.container_begin(ctx, .Container, key="content", style=alicorn.layout_style(width=w, height=h))
		alicorn.container_end(ctx)
	}
	if direction == .Row {
		if explicit {
			scope, ok := row_begin(&ctx, key="owner", height=height, overflow=mode, loc=OVERFLOW_COLUMN_SITE)
			if ok { item(&ctx, w,h) }
			row_end(&ctx, scope)
		} else if row(&ctx, key="owner", height=height, overflow=mode, loc=OVERFLOW_COLUMN_SITE) {
			item(&ctx, w,h)
		}
	} else if column(&ctx, key="owner", height=height, overflow=mode, loc=OVERFLOW_COLUMN_SITE) {
		item(&ctx, w,h)
	}
	alicorn.container_end(&ctx)
	alicorn.end_frame(&ctx)
	id, _ := alicorn.node_by_key(rt, "owner", .Scroll_Region)
	return id
}

@(test)
test_flow_overflow_converges_in_one_frame :: proc(t: ^testing.T) {
	for direction in ([]Layout_Direction{.Row, .Column}) {
		rt := alicorn.new_runtime(alicorn.Rect{0,0,120,180})
		defer alicorn.destroy_runtime(&rt)
		for size in ([][2]f32{{121,99}, {120,100}, {119,101}, {120,100}}) {
			id := overflow_flow_frame(&rt, direction, .Scroll_Both, size[0], size[1])
			if !testing.expect(t, id != 0 && !rt.hard_error) { return }
			n := rt.nodes[id]
			both := size[0] > 120 || size[1] > 100
			testing.expect_value(t, n.scrollbar_horizontal_visible, both)
			testing.expect_value(t, n.scrollbar_vertical_visible, both)
			testing.expect_value(t, n.scroll_viewport_width, f32(108 if both else 120))
			testing.expect_value(t, n.scroll_viewport_height, f32(88 if both else 100))
		}
		id := overflow_flow_frame(&rt, direction, .Scroll_X, 150, 35, height=alicorn.LAYOUT_SIZE_FIT_CONTENT)
		testing.expect_value(t, rt.nodes[id].bounds.h, f32(47))
		rt.viewport.w = 180
		_ = overflow_flow_frame(&rt, direction, .Scroll_X, 150, 35, height=alicorn.LAYOUT_SIZE_FIT_CONTENT)
		testing.expect_value(t, rt.nodes[id].bounds.h, f32(35))
	}
}

@(test)
test_horizontal_toolbar_scrolls_at_natural_button_widths :: proc(t: ^testing.T) {
	rt := alicorn.new_runtime(alicorn.Rect{0,0,140,100})
	defer alicorn.destroy_runtime(&rt)
	_ = alicorn.text_engine_load_font(&rt.text_engine, #load("../assets/fonts/AtkinsonHyperlegibleNext-Variable.ttf"))
	ctx, _ := alicorn.begin_frame(&rt)
	alicorn.container_begin(&ctx, .Root, key="root", style=alicorn.layout_style(.Column))
	id: Node_ID
	if row(&ctx, height=56, overflow=.Scroll_X, gap=8) {
		id = current_container(&ctx)
		button(&ctx, "Open project")
		button(&ctx, "Export selection")
	}
	alicorn.container_end(&ctx)
	alicorn.end_frame(&ctx)
	if !testing.expect(t, id != 0 && !rt.hard_error) { return }
	n := rt.nodes[id]
	testing.expect(t, n.scrollbar_horizontal_visible && !n.scrollbar_vertical_visible)
	first, last := rt.nodes[n.children[0]], rt.nodes[n.children[1]]
	testing.expect_value(t, last.bounds.x, first.bounds.x+first.bounds.w+8)
	testing.expect_value(t, n.scroll_content_width, first.bounds.w+last.bounds.w+8)
}

@(test)
test_flow_overflow_axis_change_preserves_only_valid_offsets :: proc(t: ^testing.T) {
	rt := alicorn.new_runtime(alicorn.Rect{0,0,120,180})
	defer alicorn.destroy_runtime(&rt)
	id := overflow_flow_frame(&rt, .Row, .Scroll_Both, 200, 200)
	if !testing.expect(t, id != 0) { return }
	_ = alicorn.scroll_region_set_offset_x(&rt, id, 32)
	_ = alicorn.scroll_region_set_offset(&rt, id, 24)
	rt.scrollbar_drag_node, rt.captured_node, rt.scrollbar_drag_axis = id, id, .Horizontal
	testing.expect_value(t, overflow_flow_frame(&rt, .Row, .Scroll_Y, 200, 200, true), id)
	testing.expect(t, rt.scrollbar_drag_node == 0 && rt.captured_node == 0)
	testing.expect_value(t, rt.nodes[id].scroll_offset_y, f32(24))
	testing.expect_value(t, rt.nodes[id].scroll_offset_x, f32(0))
	_ = overflow_flow_frame(&rt, .Row, .Scroll_Both, 200, 200)
	testing.expect_value(t, rt.nodes[id].scroll_offset_y, f32(24))
	_ = alicorn.scroll_region_set_offset_x(&rt, id, 32)
	_ = overflow_flow_frame(&rt, .Row, .Scroll_X, 200, 200)
	testing.expect_value(t, rt.nodes[id].scroll_offset_x, f32(32))
	testing.expect_value(t, rt.nodes[id].scroll_offset_y, f32(0))
}

@(test)
test_column_scroll_y_uses_existing_region_and_authored_sizing :: proc(t: ^testing.T) {
	fixed := alicorn.new_runtime(alicorn.Rect{0, 0, 320, 200})
	defer alicorn.destroy_runtime(&fixed)
	if !testing.expect(t, overflow_column_fixture_describe(&fixed, .Scroll_Y, 80), "fixed viewport fixture describes") { return }
	fixed_id, fixed_found := alicorn.node_by_key(&fixed, "overflow-owner", .Scroll_Region)
	if !testing.expect(t, fixed_found, "Scroll_Y lowers the column to the retained Scroll Region") { return }
	fixed_node := fixed.nodes[fixed_id]
	testing.expect(t, fixed_node.bounds.h == 80 && fixed_node.scroll_content_height > fixed_node.scroll_viewport_height,
		"a fixed 80-unit height remains an 80-unit viewport and scrolls its taller content")
	testing.expect(t, fixed_node.focusable && fixed_node.scroll_axes == .Vertical,
		"the lowered region reuses vertical scrolling and keyboard focus")
	semantic, semantic_found := fixed.semantic_entities[alicorn.semantic_visual_id(fixed_id)]
	testing.expect(t, semantic_found && semantic.node.role == .Scroll_View &&
		alicorn.semantic_actions_has(semantic.node.actions, .Focus),
		"the ordinary column exposes the existing accessible Scroll View contract")

	fit := alicorn.new_runtime(alicorn.Rect{0, 0, 320, 200})
	defer alicorn.destroy_runtime(&fit)
	_ = overflow_column_fixture_describe(&fit, .Scroll_Y, alicorn.LAYOUT_SIZE_FIT_CONTENT, item_count=4)
	fit_id, fit_found := alicorn.node_by_key(&fit, "overflow-owner", .Scroll_Region)
	testing.expect(t, fit_found && fit.nodes[fit_id].bounds.h == 108,
		"fit-content remains natural when no maximum is authored")

	bounded := alicorn.new_runtime(alicorn.Rect{0, 0, 320, 200})
	defer alicorn.destroy_runtime(&bounded)
	_ = overflow_column_fixture_describe(&bounded, .Scroll_Y, alicorn.LAYOUT_SIZE_FIT_CONTENT,
		sizing=sizing(max_height=logical(90)), item_count=4)
	bounded_id, bounded_found := alicorn.node_by_key(&bounded, "overflow-owner", .Scroll_Region)
	testing.expect(t, bounded_found && bounded.nodes[bounded_id].bounds.h == 90 &&
		bounded.nodes[bounded_id].scroll_content_height > bounded.nodes[bounded_id].scroll_viewport_height,
		"a max-height constraint caps the fit-content viewport without changing its content extent")

	remaining := alicorn.new_runtime(alicorn.Rect{0, 0, 320, 200})
	defer alicorn.destroy_runtime(&remaining)
	_ = overflow_column_fixture_describe(&remaining, .Scroll_Y, -1, grow=1,
		with_siblings=true, item_count=8)
	remaining_id, remaining_found := alicorn.node_by_key(&remaining, "overflow-owner", .Scroll_Region)
	testing.expect(t, remaining_found && remaining.nodes[remaining_id].bounds.h == 152 &&
		remaining.nodes[remaining_id].scroll_content_height > remaining.nodes[remaining_id].scroll_viewport_height,
		"grow allocates the remaining 152-unit viewport; overflow does not force or replace sizing")
}

@(test)
test_column_overflow_transitions_keep_identity_and_cancel_scroll_state :: proc(t: ^testing.T) {
	rt := alicorn.new_runtime(alicorn.Rect{0, 0, 320, 200})
	defer alicorn.destroy_runtime(&rt)
	if !overflow_column_fixture_describe(&rt, .Scroll_Y, 80) { testing.expect(t, false, "initial Scroll_Y frame describes"); return }
	owner, owner_found := alicorn.node_by_key(&rt, "overflow-owner", .Scroll_Region)
	child, child_found := alicorn.node_by_key(&rt, "overflow-focus", .Button)
	if !testing.expect(t, owner_found && child_found, "owner and child exist") { return }
	if !testing.expect(t, alicorn.scroll_region_set_offset(&rt, owner, 60), "the Scroll_Y region accepts a retained offset") { return }
	if !testing.expect(t, alicorn.focus(&rt, child), "a descendant control can receive keyboard focus") { return }
	if !overflow_column_fixture_describe(&rt, .Scroll_Y, 80) { testing.expect(t, false, "unchanged Scroll_Y frame describes"); return }
	testing.expect(t, rt.nodes[owner].scroll_offset_y == 60 && rt.focused == child,
		"an unchanged description preserves scroll offset and descendant focus")
	if !overflow_column_fixture_describe(&rt, .Scroll_Y, 80, item_count=2) { testing.expect(t, false, "shortened content frame describes"); return }
	testing.expect(t, rt.nodes[owner].scroll_offset_y == 0 && rt.focused == child,
		"content shrink clamps the offset while keeping descendant focus")
	if !overflow_column_fixture_describe(&rt, .Visible, 80) { testing.expect(t, false, "Visible frame describes"); return }
	visible_owner, visible_found := alicorn.node_by_key(&rt, "overflow-owner", .Container)
	visible_child, visible_child_found := alicorn.node_by_key(&rt, "overflow-focus", .Button)
	if !testing.expect(t, visible_found && visible_child_found && visible_owner == owner && visible_child == child,
		"switching overflow changes the owner kind while preserving its identity and descendant identity") { return }
	testing.expect(t, rt.focused == child, "a focused descendant remains focused across the overflow transition")
	testing.expect(t, rt.nodes[visible_owner].scroll_offset_y == 0,
		"disabling scrolling resets its retained offsets")
	_, stale_scroll_semantic := rt.semantic_entities[alicorn.semantic_visual_id(visible_owner)]
	testing.expect(t, !stale_scroll_semantic, "disabling scrolling removes the Scroll View semantic")

	if !overflow_column_fixture_describe(&rt, .Scroll_Y, 80) { testing.expect(t, false, "Scroll_Y can be restored"); return }
	restored_owner, restored_found := alicorn.node_by_key(&rt, "overflow-owner", .Scroll_Region)
	testing.expect(t, restored_found && restored_owner == owner && rt.nodes[restored_owner].scroll_offset_y == 0,
		"re-enabling scrolling keeps the owner identity and starts at the beginning")
	_ = alicorn.focus(&rt, restored_owner)
	rt.scrollbar_drag_node = restored_owner
	rt.captured_node = restored_owner
	if !overflow_column_fixture_describe(&rt, .Clip, 80) { testing.expect(t, false, "Clip frame describes"); return }
	clip_owner, clip_found := alicorn.node_by_key(&rt, "overflow-owner", .Container)
	testing.expect(t, clip_found && clip_owner == owner && rt.focused != owner,
		"disabling a focused Scroll View removes focus from the now nonfocusable owner")
	testing.expect(t, rt.scrollbar_drag_node == 0 && rt.captured_node == 0,
		"disabling scrolling cancels a captured scrollbar drag before stale geometry can receive input")
}

@(test)
test_column_overflow_lexical_and_explicit_scopes_match :: proc(t: ^testing.T) {
	lexical := alicorn.new_runtime(alicorn.Rect{0, 0, 320, 200})
	defer alicorn.destroy_runtime(&lexical)
	explicit := alicorn.new_runtime(alicorn.Rect{0, 0, 320, 200})
	defer alicorn.destroy_runtime(&explicit)
	if !overflow_column_fixture_describe(&lexical, .Scroll_Y, 80) ||
	   !overflow_column_fixture_describe(&explicit, .Scroll_Y, 80, explicit=true) {
		testing.expect(t, false, "both scope forms describe"); return
	}
	testing.expect(t, !lexical.hard_error && !explicit.hard_error,
		"lexical and explicit scrolling columns close without diagnostics")
	testing.expect_value(t, scope_tree_text(&explicit), scope_tree_text(&lexical))
}

@(test)
test_nested_column_overflow_keeps_independent_scroll_owners :: proc(t: ^testing.T) {
	rt := alicorn.new_runtime(alicorn.Rect{0, 0, 320, 220})
	defer alicorn.destroy_runtime(&rt)
	ctx, build := alicorn.begin_frame(&rt)
	if !build { testing.expect(t, false, "nested overflow frame opens"); return }
	alicorn.container_begin(&ctx, .Root, key="overflow-nested-root",
		style=alicorn.layout_style(.Column, width=320, height=220))
	if column(&ctx, key="overflow-nested-outer", height=120, gap=4,
		overflow=.Scroll_Y, loc=OVERFLOW_COLUMN_SITE, label="Outer") {
		if column(&ctx, key="overflow-nested-inner", height=60, gap=4,
			overflow=.Scroll_Y, loc=OVERFLOW_COLUMN_SITE, label="Inner") {
			overflow_column_fixture_items(&ctx, 6)
		}
		for index in 0..<6 {
			_ = button(&ctx, "Outer item", key=alicorn.key_u64(u64(100+index)), height=24)
		}
	}
	alicorn.container_end(&ctx)
	alicorn.end_frame(&ctx)
	outer, outer_found := alicorn.node_by_key(&rt, "overflow-nested-outer", .Scroll_Region)
	inner, inner_found := alicorn.node_by_key(&rt, "overflow-nested-inner", .Scroll_Region)
	if !testing.expect(t, outer_found && inner_found && outer != inner,
		"nested overflow Columns retain two independent Scroll Regions") { return }
	if !testing.expect(t, alicorn.scroll_region_set_offset(&rt, inner, 24), "the inner region scrolls independently") { return }
	if !testing.expect(t, alicorn.scroll_region_set_offset(&rt, outer, 24), "the outer region scrolls independently") { return }
	testing.expect(t, rt.nodes[inner].scroll_offset_y == 24 && rt.nodes[outer].scroll_offset_y == 24,
		"nested owners retain their own offsets without adding a wrapper node")
}

ui_percent_test_describe_root_children :: proc(rt: ^alicorn.Runtime, viewport_width, fraction: f32) -> (root, first, second: alicorn.Node_ID) {
	rt.viewport = alicorn.Rect{0, 0, viewport_width, 200}
	alicorn.invalidate_root(rt, "percentage sizing fixture")
	ctx, build := alicorn.begin_frame(rt)
	if !build { return }
	root = alicorn.container_begin(&ctx, .Root, key="percent-root", style=alicorn.layout_style(.Row, padding=20, gap=16))
	if root == 0 { return }
	if layout_sized(&ctx, alicorn.layout_style(.Column, height=30), sizing(width=percent(fraction)), key="percent-first", label="first percent") {
		first = ctx.runtime.pending[len(ctx.runtime.pending)-1].description.id
	}
	if layout_sized(&ctx, alicorn.layout_style(.Column, height=30), sizing(width=percent(fraction)), key="percent-second", label="second percent") {
		second = ctx.runtime.pending[len(ctx.runtime.pending)-1].description.id
	}
	alicorn.container_end(&ctx)
	alicorn.end_frame(&ctx)
	return
}

ui_percent_test_describe_content_parent :: proc(rt: ^alicorn.Runtime) {
	alicorn.invalidate_root(rt, "percentage cycle rejection fixture")
	ctx, build := alicorn.begin_frame(rt)
	if !build { return }
	alicorn.container_begin(&ctx, .Root, key="percent-cycle-root", style=alicorn.layout_style(.Column, width=400, height=160))
	if layout(&ctx, alicorn.layout_style(.Column, max_width=520, height=80), key="percent-content-parent", label="bounded content parent") {
		_ = layout_sized(&ctx, alicorn.layout_style(.Column, height=24), sizing(width=percent(0.5)), key="percent-cycle-child", label="cyclic percent")
	}
	alicorn.container_end(&ctx)
	alicorn.end_frame(&ctx)
}

ui_percent_test_describe_fixed_parent :: proc(rt: ^alicorn.Runtime) -> (parent, first, capped: alicorn.Node_ID) {
	rt.viewport = alicorn.Rect{0, 0, 600, 200}
	alicorn.invalidate_root(rt, "fixed-parent percentage fixture")
	ctx, build := alicorn.begin_frame(rt)
	if !build { return }
	alicorn.container_begin(&ctx, .Root, key="fixed-percent-root", style=alicorn.layout_style(.Column, width=600, height=180))
	if layout(&ctx, alicorn.layout_style(.Row, width=400, height=80, padding=20, gap=10), key="fixed-percent-parent", label="fixed parent") {
		parent = ctx.runtime.pending[len(ctx.runtime.pending)-1].description.id
		if layout_sized(&ctx, alicorn.layout_style(.Column, height=30), sizing(width=percent(0.75)), key="fixed-percent-first", label="first fixed percent") {
			first = ctx.runtime.pending[len(ctx.runtime.pending)-1].description.id
		}
		if layout_sized(&ctx, alicorn.layout_style(.Column, height=30), sizing(width=percent(0.75), max_width=logical(250)), key="fixed-percent-capped", label="capped fixed percent") {
			capped = ctx.runtime.pending[len(ctx.runtime.pending)-1].description.id
		}
	}
	alicorn.container_end(&ctx)
	alicorn.end_frame(&ctx)
	return
}

ui_percent_test_cached_item :: proc(
	ctx: ^UI,
	key: string,
	fraction: f32,
	fixed_width: f32,
	percentage: bool,
	with_text: bool = false,
) -> (item, text_node: alicorn.Node_ID) {
	declaration := sizing(width=logical(fixed_width))
	if percentage { declaration = sizing(width=percent(fraction)) }
	if layout_sized(ctx, alicorn.layout_style(.Column, height=alicorn.LAYOUT_SIZE_FIT_CONTENT),
		declaration, key=key, label=key) {
		item = ctx.runtime.pending[len(ctx.runtime.pending)-1].description.id
		if with_text {
			text_node = text(ctx,
				"Retained percentage width changes must update text wrapping and measured layout instead of keeping a result derived from the earlier parent width.",
				key="cached-percent-first-text")
		}
	}
	return
}

ui_percent_test_cached_region_frame :: proc(
	rt: ^alicorn.Runtime,
	parent_width: f32,
	parent_grow: f32,
	parent_revision: u64,
	include_percent_children: bool,
	replace_first_with_fixed: bool = false,
) -> (parent, sibling: alicorn.Node_ID) {
	rt.viewport = alicorn.Rect{0, 0, 800, 400}
	alicorn.invalidate_root(rt, "cached percentage parent description")
	ctx, build := alicorn.begin_frame(rt)
	if !build { return }
	alicorn.container_begin(&ctx, .Root, key="cached-percent-test-root", style=alicorn.layout_style(.Column))
	parent_style := alicorn.layout_style(.Column, width=parent_width, height=160, grow=parent_grow)
	parent_id, parent_reused := alicorn.region_begin(&ctx, "cached-percent-parent", parent_revision, style=parent_style)
	parent = parent_id
	if !parent_reused {
		if include_percent_children {
			_, _ = ui_percent_test_cached_item(&ctx, "cached-percent-first", 0.5, 0, true, with_text=true)
			_, _ = ui_percent_test_cached_item(&ctx, "cached-percent-second", 0.25, 0, true)
		} else if replace_first_with_fixed {
			_, _ = ui_percent_test_cached_item(&ctx, "cached-percent-first", 0, 84, false)
		}
		alicorn.region_end(&ctx, parent, parent_reused, 0)
	}
	sibling_id, sibling_reused := alicorn.region_begin(&ctx, "cached-percent-sibling", 1,
		style=alicorn.layout_style(.Column, width=120, height=60))
	sibling = sibling_id
	if !sibling_reused {
		_, _ = ui_percent_test_cached_item(&ctx, "cached-percent-sibling-child", 0, 64, false)
		alicorn.region_end(&ctx, sibling, sibling_reused, 0)
	}
	alicorn.container_end(&ctx)
	alicorn.end_frame(&ctx)
	return
}

ui_percent_test_describe_modal_panel :: proc(rt: ^alicorn.Runtime, viewport_width, viewport_height: f32) -> (overlay, panel_id: alicorn.Node_ID) {
	rt.viewport = alicorn.Rect{0, 0, viewport_width, viewport_height}
	alicorn.invalidate_root(rt, "modal percentage panel fixture")
	ctx, build := alicorn.begin_frame(rt)
	if !build { return }
	overlay = alicorn.modal_overlay_begin(&ctx, "percent-panel-overlay",
		style=alicorn.layout_style(.Column, grow=1, padding=24, align=.Center, justify=.Center))
	if panel(&ctx,
		key="percent-modal-panel",
		height=80,
		padding=12,
		sizing=sizing(width=percent(1), max_width=logical(520)),
		label="percentage modal panel",
	) {
		panel_id = ctx.runtime.pending[len(ctx.runtime.pending)-1].description.id
		_ = text(&ctx, "Responsive panel content")
	}
	alicorn.modal_overlay_end(&ctx)
	alicorn.end_frame(&ctx)
	return
}

@(test)
test_typed_sizing_lowers_to_legacy_layout_style_and_rejects_ambiguity :: proc(t: ^testing.T) {
	declaration := sizing(
		width=logical(240),
		height=fit_content(),
		min_width=logical(100),
		max_width=logical(300),
		min_height=logical(24),
		grow=expand(1.5),
	)
	base := layout_style(.Row, padding=8, gap=6, align=.Center, clip=true)
	lowered, valid := resolve_sizing(base, declaration)
	expected := alicorn.layout_style(.Row, width=240, height=alicorn.LAYOUT_SIZE_FIT_CONTENT,
		min_width=100, max_width=300, min_height=24, grow=1.5, padding=8, gap=6, align=.Center, clip=true)
	testing.expect(t, valid && lowered == expected,
		"typed fixed, fit, expand, and bound declarations should normalize to the existing style representation")

	invalid_fit_bound := sizing(min_width=fit_content())
	_, valid = resolve_sizing(base, invalid_fit_bound)
	testing.expect(t, !valid, "fit-content is not a valid minimum bound")
	fit_width := sizing(width=fit_content())
	fit_width_style: alicorn.Layout_Style
	fit_width_style, valid = resolve_sizing(base, fit_width)
	testing.expect(t, valid && fit_width_style.width == alicorn.LAYOUT_SIZE_FIT_CONTENT,
		"fit-content width lowers to LAYOUT_SIZE_FIT_CONTENT (#276)")
	invalid_nan := sizing(width=logical(math.nan_f32()))
	_, valid = resolve_sizing(base, invalid_nan)
	testing.expect(t, !valid, "non-finite logical extents should be rejected")
	_, valid = resolve_sizing(base, sizing(width=percent(0.5)))
	testing.expect(t, !valid, "the context-free normalizer must reject percentages that need a parent")
	invalid_bounds := sizing(min_width=logical(300), max_width=logical(100))
	_, valid = resolve_sizing(base, invalid_bounds)
	testing.expect(t, !valid, "minimum greater than maximum should be rejected instead of normalized silently")
	conflicting_base := alicorn.layout_style(.Row, width=200)
	_, valid = resolve_sizing(conflicting_base, sizing(width=logical(240)))
	testing.expect(t, !valid, "conflicting legacy and typed declarations should be rejected")
	invalid_expand := sizing(grow=expand(0))
	_, valid = resolve_sizing(base, invalid_expand)
	testing.expect(t, !valid, "expansion weights must be finite and positive")
}

@(test)
test_panel_typed_height_replaces_implicit_fit_default_but_not_explicit_legacy_height :: proc(t: ^testing.T) {
	rt := alicorn.new_runtime(alicorn.Rect{0, 0, 360, 240})
	defer alicorn.destroy_runtime(&rt)
	ctx, build := alicorn.begin_frame(&rt)
	if !build { testing.expect(t, false, "the panel default normalization fixture should build"); return }
	alicorn.container_begin(&ctx, .Root, key="panel-default-normalization-root",
		style=alicorn.layout_style(.Column, width=360, height=240))
	opened := false
	panel_id := alicorn.Node_ID(0)
	if panel(&ctx, key="typed-panel-height",
		sizing=sizing(height=logical(120)), label="typed panel height") {
		opened = true
		panel_id = ctx.runtime.pending[len(ctx.runtime.pending)-1].description.id
	}
	alicorn.container_end(&ctx)
	alicorn.end_frame(&ctx)
	node, found := rt.nodes[panel_id]
	testing.expect(t, opened, "a typed height should replace panel's implicit fit-content default")
	testing.expect(t, found, "the typed panel should be retained")
	testing.expect(t, found && node.bounds.h == 120,
		"the panel should lay out at the requested 120-unit extent")
	testing.expect(t, !rt.hard_error, rt.diagnostic)

	conflict := alicorn.new_runtime(alicorn.Rect{0, 0, 360, 240})
	defer alicorn.destroy_runtime(&conflict)
	conflict_ctx, conflict_build := alicorn.begin_frame(&conflict)
	if !conflict_build { testing.expect(t, false, "the conflicting panel fixture should build"); return }
	alicorn.container_begin(&conflict_ctx, .Root, key="panel-default-conflict-root",
		style=alicorn.layout_style(.Column, width=360, height=240))
	conflict_opened := false
	if panel(&conflict_ctx, key="conflicting-panel-height", height=80,
		sizing=sizing(height=logical(120)), label="conflicting panel height") {
		conflict_opened = true
	}
	alicorn.container_end(&conflict_ctx)
	alicorn.end_frame(&conflict_ctx)
	testing.expect(t, !conflict_opened && conflict.hard_error &&
		strings.contains(conflict.diagnostic, "conflicting") && strings.contains(conflict.diagnostic, "ui_authoring_test.odin:"),
		"a typed height must still reject a conflicting non-default legacy height with a source-located diagnostic")
}

@(test)
test_percentage_width_resolves_from_definite_parent_and_matches_fresh_layout :: proc(t: ^testing.T) {
	incremental := alicorn.new_runtime(alicorn.Rect{0, 0, 600, 200})
	defer alicorn.destroy_runtime(&incremental)
	root, first, second := ui_percent_test_describe_root_children(&incremental, 600, 0.75)
	if root == 0 || first == 0 || second == 0 { testing.expect(t, false, "percentage children should be described"); return }
	testing.expect(t, incremental.nodes[first].bounds.w == 420 && incremental.nodes[second].bounds.w == 420,
		"75% widths should use the root inner width after padding")
	testing.expect(t, incremental.nodes[second].bounds.x == 456 && incremental.nodes[second].bounds.x+incremental.nodes[second].bounds.w > 600,
		"percentages totaling over 100% should retain their preferred sizes and overflow through the ordinary Row allocator")
	first_id, second_id := first, second
	first_description_hash := incremental.nodes[first].description_hash
	first_layout_hash := incremental.nodes[first].layout_hash

	root, first, second = ui_percent_test_describe_root_children(&incremental, 800, 0.75)
	testing.expect(t, root != 0 && first == first_id && second == second_id,
		"resizing the viewport must preserve percentage child identities")
	testing.expect(t, incremental.nodes[first].bounds.w == 570 && incremental.nodes[second].bounds.w == 570,
		"the next description must resolve percentages from the new viewport without using prior geometry")
	testing.expect(t, incremental.nodes[first].description_hash == first_description_hash &&
		incremental.nodes[first].layout_hash != first_layout_hash,
		"viewport-relative sizing must change retained layout inputs without changing paint/description inputs")

	previous_layout_hash := incremental.nodes[first].layout_hash
	root, first, second = ui_percent_test_describe_root_children(&incremental, 800, 0.5)
	testing.expect(t, root != 0 && first == first_id && second == second_id &&
		incremental.nodes[first].bounds.w == 380 && incremental.nodes[second].bounds.w == 380,
		"changing a percentage must update layout while retaining the same Node_IDs")
	testing.expect(t, incremental.nodes[first].description_hash == first_description_hash &&
		incremental.nodes[first].layout_hash != previous_layout_hash,
		"changing the percentage must advance only the retained layout input")

	fresh := alicorn.new_runtime(alicorn.Rect{0, 0, 800, 200})
	defer alicorn.destroy_runtime(&fresh)
	_, fresh_first, fresh_second := ui_percent_test_describe_root_children(&fresh, 800, 0.5)
	testing.expect(t, fresh_first == first_id && fresh_second == second_id &&
		incremental.nodes[first].bounds == fresh.nodes[fresh_first].bounds &&
		incremental.nodes[second].bounds == fresh.nodes[fresh_second].bounds,
		"incremental and fresh runtimes must produce identical geometry for the same sizing inputs")

	root, first, second = ui_percent_test_describe_root_children(&incremental, 440, 0.5)
	root_bounds := incremental.nodes[root].bounds
	second_bounds := incremental.nodes[second].bounds
	testing.expect(t, incremental.nodes[first].bounds.w == 200 && second_bounds.x == 236 &&
		second_bounds.x+second_bounds.w == 436 && second_bounds.x+second_bounds.w > root_bounds.x+root_bounds.w-20,
		"two 50% widths in a 400-unit inner row request 200 each; their 16-unit gap overflows the inner extent by 16")
}

@(test)
test_cached_region_percentage_dependencies_follow_parent_resize_and_replay_freshly :: proc(t: ^testing.T) {
	incremental := alicorn.new_runtime(alicorn.Rect{0, 0, 800, 400})
	defer alicorn.destroy_runtime(&incremental)
	parent, sibling := ui_percent_test_cached_region_frame(&incremental, 400, 0, 1, true)
	first, first_found := alicorn.node_by_key(&incremental, alicorn.key_string("cached-percent-first"), .Container)
	second, second_found := alicorn.node_by_key(&incremental, alicorn.key_string("cached-percent-second"), .Container)
	text_id, text_found := alicorn.node_by_key(&incremental, alicorn.key_string("cached-percent-first-text"), .Text)
	sibling_child, sibling_child_found := alicorn.node_by_key(&incremental, alicorn.key_string("cached-percent-sibling-child"), .Container)
	if parent == 0 || !first_found || !second_found || !text_found || sibling == 0 || !sibling_child_found {
		testing.expect(t, false, "the cached percentage fixture should create both percentage children and an independent sibling")
		return
	}
	first_id, second_id, text_node_id := first, second, text_id
	first_description_hash := incremental.nodes[first].description_hash
	first_layout_hash := incremental.nodes[first].layout_hash
	sibling_bounds := incremental.nodes[sibling_child].bounds
	sibling_layout_hash := incremental.nodes[sibling_child].layout_hash
	text_constraints_before := incremental.measure_states[text_id].cache_key.constraints.width.max
	measure_misses_before := incremental.stats.measure_cache_misses
	visits_before := incremental.stats.reconcile_nodes_visited
	skipped_before := incremental.stats.regions_skipped

	parent, sibling = ui_percent_test_cached_region_frame(&incremental, 600, 0, 1, true)
	first, first_found = alicorn.node_by_key(&incremental, alicorn.key_string("cached-percent-first"), .Container)
	second, second_found = alicorn.node_by_key(&incremental, alicorn.key_string("cached-percent-second"), .Container)
	text_id, text_found = alicorn.node_by_key(&incremental, alicorn.key_string("cached-percent-first-text"), .Text)
	sibling_child, sibling_child_found = alicorn.node_by_key(&incremental, alicorn.key_string("cached-percent-sibling-child"), .Container)
	if !first_found || !second_found || !text_found || !sibling_child_found {
		testing.expect(t, false, "reusing the region should retain its percentage children and independent sibling")
		return
	}
	text_constraints_after := incremental.measure_states[text_id].cache_key.constraints.width.max
	measure_misses_after := incremental.stats.measure_cache_misses
	testing.expect(t, parent != 0 && sibling != 0 && first == first_id && second == second_id && text_id == text_node_id,
		"a cached subtree resize must preserve all retained identities")
	testing.expect(t, incremental.stats.regions_skipped-skipped_before == 2 &&
		incremental.stats.reconcile_nodes_visited-visits_before == 3,
		"the parent basis change should update retained descendants without rebuilding either region body")
	testing.expect(t, incremental.nodes[first].style.width == 300 && incremental.nodes[second].style.width == 150 &&
		incremental.nodes[first].bounds.w == 300 && incremental.nodes[second].bounds.w == 150,
		"multiple cached percentage children should each follow the new definite parent width")
	testing.expect(t, incremental.nodes[first].description_hash == first_description_hash &&
		incremental.nodes[first].layout_hash != first_layout_hash,
		"the retained percentage update should change layout inputs without changing description identity")
	testing.expect(t, text_constraints_after != text_constraints_before,
		"a changed percentage basis should update the retained text measurement constraint")
	testing.expect(t, measure_misses_after > measure_misses_before,
		"a changed retained text constraint should miss its prior measurement cache entry")
	testing.expect(t, incremental.nodes[sibling_child].bounds == sibling_bounds &&
		incremental.nodes[sibling_child].layout_hash == sibling_layout_hash &&
		!alicorn.dirty_has(incremental.nodes[sibling_child].dirty, .Layout),
		"an unrelated cached sibling should keep its geometry and remain clean")

	fresh := alicorn.new_runtime(alicorn.Rect{0, 0, 800, 400})
	defer alicorn.destroy_runtime(&fresh)
	_, _ = ui_percent_test_cached_region_frame(&fresh, 600, 0, 1, true)
	fresh_first, fresh_first_found := alicorn.node_by_key(&fresh, alicorn.key_string("cached-percent-first"), .Container)
	fresh_second, fresh_second_found := alicorn.node_by_key(&fresh, alicorn.key_string("cached-percent-second"), .Container)
	fresh_text, fresh_text_found := alicorn.node_by_key(&fresh, alicorn.key_string("cached-percent-first-text"), .Text)
	testing.expect(t, fresh_first_found && fresh_second_found && fresh_text_found &&
		incremental.nodes[first].bounds == fresh.nodes[fresh_first].bounds &&
		incremental.nodes[second].bounds == fresh.nodes[fresh_second].bounds &&
		incremental.nodes[text_id].bounds == fresh.nodes[fresh_text].bounds &&
		incremental.measure_states[text_id].cache_key.constraints.width == fresh.measure_states[fresh_text].cache_key.constraints.width,
		"cached-region percentage resize should match a fresh runtime's child geometry and text constraints")
}

@(test)
test_percentage_width_tracks_viewport_resize_during_retained_only_layout :: proc(t: ^testing.T) {
	rt := alicorn.new_runtime(alicorn.Rect{0, 0, 600, 200})
	defer alicorn.destroy_runtime(&rt)
	root, first, second := ui_percent_test_describe_root_children(&rt, 600, 0.75)
	if root == 0 || first == 0 || second == 0 { testing.expect(t, false, "the root-relative percentage fixture should build"); return }
	first_id, second_id := first, second
	viewport_before := rt.nodes[first].bounds.w
	visits_before := rt.stats.reconcile_nodes_visited
	frames_before := rt.stats.frames_built
	rt.viewport = alicorn.Rect{0, 0, 800, 200}
	rt.layout_pending = true
	rt.frame_open = true
	ctx := alicorn.UI{runtime=&rt}
	alicorn.end_presentation_frame(&ctx)
	testing.expect(t, viewport_before == 420 && rt.nodes[first].bounds.w == 570 && rt.nodes[second].bounds.w == 570,
		"percentage children of Root should follow the new viewport basis without an application description")
	testing.expect(t, first == first_id && second == second_id &&
		rt.stats.reconcile_nodes_visited == visits_before && rt.stats.frames_built == frames_before,
		"retained-only viewport resizing should preserve identities and avoid rebuilding application descriptions")
	fresh := alicorn.new_runtime(alicorn.Rect{0, 0, 800, 200})
	defer alicorn.destroy_runtime(&fresh)
	_, fresh_first, fresh_second := ui_percent_test_describe_root_children(&fresh, 800, 0.75)
	testing.expect(t, rt.nodes[first].bounds == fresh.nodes[fresh_first].bounds &&
		rt.nodes[second].bounds == fresh.nodes[fresh_second].bounds,
		"retained-only Root percentage reflow should match the fresh-runtime geometry")
}

@(test)
test_cached_percentage_parent_that_loses_definiteness_reports_and_drops_stale_width :: proc(t: ^testing.T) {
	rt := alicorn.new_runtime(alicorn.Rect{0, 0, 800, 400})
	defer alicorn.destroy_runtime(&rt)
	_, _ = ui_percent_test_cached_region_frame(&rt, 400, 0, 1, true)
	first, found := alicorn.node_by_key(&rt, alicorn.key_string("cached-percent-first"), .Container)
	if !found { testing.expect(t, false, "the percentage child should exist before its parent changes"); return }
	_, _ = ui_percent_test_cached_region_frame(&rt, -1, 1, 1, true)
	testing.expect(t, rt.hard_error && strings.contains(rt.diagnostic, "no longer has an independently definite width") &&
		strings.contains(rt.diagnostic, "cached-percent-parent"),
		"a reused percentage relationship whose parent becomes growing must report the changed definiteness")
	testing.expect(t, rt.nodes[first].style.width == -1,
		"an invalidated parent relationship must discard the previous resolved width instead of keeping stale geometry")
}

@(test)
test_percent_sidecar_is_removed_when_declaration_changes_or_node_retires :: proc(t: ^testing.T) {
	rt := alicorn.new_runtime(alicorn.Rect{0, 0, 800, 400})
	defer alicorn.destroy_runtime(&rt)
	_, _ = ui_percent_test_cached_region_frame(&rt, 400, 0, 1, true)
	first, first_found := alicorn.node_by_key(&rt, alicorn.key_string("cached-percent-first"), .Container)
	second, second_found := alicorn.node_by_key(&rt, alicorn.key_string("cached-percent-second"), .Container)
	if !first_found || !second_found { testing.expect(t, false, "the percentage declarations should be retained before replacement"); return }
	_, _ = ui_percent_test_cached_region_frame(&rt, 600, 0, 2, false, replace_first_with_fixed=true)
	_, first_found = alicorn.node_by_key(&rt, alicorn.key_string("cached-percent-first"), .Container)
	_, second_found = alicorn.node_by_key(&rt, alicorn.key_string("cached-percent-second"), .Container)
	_, first_dependency_found := rt.percent_width_dependencies[first]
	_, second_dependency_found := rt.percent_width_dependencies[second]
	testing.expect(t, first_found && !second_found && !first_dependency_found && !second_dependency_found,
		"replacing one declaration with fixed sizing and retiring another node must remove both old sidecar relationships")
	_, _ = ui_percent_test_cached_region_frame(&rt, 700, 0, 2, false, replace_first_with_fixed=true)
	testing.expect(t, rt.nodes[first].style.width == 84,
		"later parent resizes must not overwrite the fixed replacement after its percentage sidecar was removed")
}

@(test)
test_percentage_width_uses_fixed_parent_inner_width_and_existing_bounds :: proc(t: ^testing.T) {
	rt := alicorn.new_runtime(alicorn.Rect{0, 0, 600, 200})
	defer alicorn.destroy_runtime(&rt)
	parent, first, capped := ui_percent_test_describe_fixed_parent(&rt)
	if parent == 0 || first == 0 || capped == 0 { testing.expect(t, false, "fixed-parent percentage fixture should build"); return }
	testing.expect(t, rt.nodes[parent].bounds.w == 400 && rt.nodes[first].bounds.w == 270,
		"a fixed nested parent should resolve percentages against its 360-unit inner width")
	testing.expect(t, rt.nodes[first].bounds.x == 20 && rt.nodes[capped].bounds.x == 300 && rt.nodes[capped].bounds.w == 250,
		"parent padding, sibling gap, and child max-width should retain their existing independent allocator semantics")
}

@(test)
test_panel_percentage_width_uses_modal_viewport_without_wrapper_node :: proc(t: ^testing.T) {
	rt := alicorn.new_runtime(alicorn.Rect{0, 0, 360, 280})
	defer alicorn.destroy_runtime(&rt)
	overlay, panel_id := ui_percent_test_describe_modal_panel(&rt, 360, 280)
	if overlay == 0 || panel_id == 0 { testing.expect(t, false, "percentage panel should build in a viewport-sized modal"); return }
	first_panel := panel_id
	panel_node := rt.nodes[panel_id]
	testing.expect(t, panel_node.bounds.w == 312 && panel_node.parent == overlay && len(rt.nodes[overlay].children) == 1,
		"a modal panel should use the overlay's viewport width after its 24-unit side padding without adding a wrapper node")
	first_layout_hash := panel_node.layout_hash
	first_description_hash := panel_node.description_hash

	overlay, panel_id = ui_percent_test_describe_modal_panel(&rt, 1200, 800)
	testing.expect(t, overlay != 0 && panel_id == first_panel && rt.nodes[panel_id].bounds.w == 520,
		"resizing the viewport should preserve panel identity while ordinary max-width negotiation caps its width")
	testing.expect(t, rt.nodes[panel_id].layout_hash != first_layout_hash && rt.nodes[panel_id].description_hash == first_description_hash,
		"the percentage should update only layout inputs while preserving the panel's retained description identity")
	children := rt.nodes[overlay].children
	testing.expect(t, len(children) == 1 && children[0] == panel_id,
		"panel sizing should resolve directly on the existing surface node")
}

@(test)
test_percentage_width_rejects_content_dependent_parent_with_source_diagnostic :: proc(t: ^testing.T) {
	rt := alicorn.new_runtime(alicorn.Rect{0, 0, 600, 200})
	defer alicorn.destroy_runtime(&rt)
	ui_percent_test_describe_content_parent(&rt)
	testing.expect(t, rt.hard_error && strings.contains(rt.diagnostic, "definite parent width") &&
		strings.contains(rt.diagnostic, "maximum width alone does not make it definite") &&
		strings.contains(rt.diagnostic, "ui_authoring_test.odin:"),
		"a percentage under a content-sized parent with finite max width must be rejected with its source location")
	cycle_child_retained := false
	for _, node in rt.nodes { if node.label == "cyclic percent" { cycle_child_retained = true } }
	testing.expect(t, !cycle_child_retained,
		"a rejected percentage must not silently emit a child with an unrelated width")
}

UI_Bound_Control_Test_App :: struct {
	enabled: bool,
	gain: f32,
	checkbox_changed: bool,
	slider_changed: bool,
}

ui_bound_control_test_render :: proc(app: ^UI_Bound_Control_Test_App, ctx: ^UI) {
	if column(ctx, key="bound-control-column", width=320, height=120, gap=4) {
		app.checkbox_changed = checkbox(ctx, "Enabled", &app.enabled, key="bound-enabled", height=32)
		app.slider_changed = slider_f32(ctx, "Gain", &app.gain, 0, 1, step=0.1, key="bound-gain", height=32)
	}
}

ui_bound_control_test_frame :: proc(rt: ^alicorn.Runtime, app: ^UI_Bound_Control_Test_App) -> bool {
	ctx, build := alicorn.begin_frame(rt)
	if !build { return false }
	alicorn.container_begin(&ctx, .Root, key="bound-controls-root", style=alicorn.layout_style(.Column, width=360, height=140))
	ui_bound_control_test_render(app, &ctx)
	alicorn.container_end(&ctx)
	alicorn.end_frame(&ctx)
	return true
}

ui_repeated_checkbox :: proc(ctx: ^UI, label: string, value: ^bool, key: string) -> bool {
	return checkbox(ctx, label, value, key=key)
}

@(test)
test_beginner_ui_controls_expose_accessible_names_and_preserve_field_semantics :: proc(t: ^testing.T) {
	rt := alicorn.new_runtime(alicorn.Rect{0, 0, 360, 280})
	defer alicorn.destroy_runtime(&rt)
	buffer, buffer_ok := text_buffer("Alicorn")
	if !buffer_ok { testing.expect(t, false, "managed UI text buffer should initialize"); return }
	defer text_buffer_destroy(&buffer)
	app := UI_Authoring_Test_App{name=&buffer, gain=0.5, selected_icon=true}
	testing.expect(t, ui_authoring_test_frame(&rt, &app), "the authoring example should describe its initial frame")

	static_id := app.static_text
	decorative_id := app.decorative_text
	static_found := static_id != 0
	decorative_found := decorative_id != 0
	checkbox_id, checkbox_found := alicorn.node_by_key(&rt, "authoring-enabled", .Checkbox)
	slider_id, slider_found := alicorn.node_by_key(&rt, "authoring-gain", .Slider)
	button_id, button_found := alicorn.node_by_key(&rt, "authoring-search-button", .Button)
	selected_button_id, selected_button_found := alicorn.node_by_key(&rt, "authoring-selected-icon-button", .Button)
	static, static_semantic_found := rt.semantic_entities[alicorn.semantic_visual_id(static_id)]
	_, decorative_semantic_found := rt.semantic_entities[alicorn.semantic_visual_id(decorative_id)]
	field, field_found := rt.semantic_entities[alicorn.semantic_visual_id(app.field)]
	checkbox_semantic, checkbox_semantic_found := rt.semantic_entities[alicorn.semantic_visual_id(checkbox_id)]
	slider_semantic, slider_semantic_found := rt.semantic_entities[alicorn.semantic_visual_id(slider_id)]
	button_semantic, button_semantic_found := rt.semantic_entities[alicorn.semantic_visual_id(button_id)]
	selected_button_semantic, selected_button_semantic_found := rt.semantic_entities[alicorn.semantic_visual_id(selected_button_id)]
	field_actions := field.node.actions
	static_node := static.node
	checkbox_node := checkbox_semantic.node
	slider_node := slider_semantic.node
	button_node := button_semantic.node
	selected_button_node := selected_button_semantic.node
	_ = checkbox_found
	_ = slider_found
	_ = button_found
	_ = selected_button_found
	testing.expect(t, static_found && static_semantic_found && static_node.role == .Static_Text && static_node.value == "Accessible status",
		"ordinary ui.text should expose informational text as a static-text semantic")
	testing.expect(t, decorative_found && !decorative_semantic_found,
		"decorative text should remain visual-only when explicitly requested")
	testing.expect(t, field_found && field.node.role == .Text_Field && field.node.label == "Name" && field.node.value == "Alicorn" &&
		alicorn.semantic_actions_has(field_actions, .Focus) &&
		alicorn.semantic_actions_has(field_actions, .Set_Value) &&
		alicorn.semantic_actions_has(field_actions, .Set_Text_Selection),
		"ui.text_field should name the control while preserving its value and editing actions")
	testing.expect(t, checkbox_semantic_found && checkbox_node.role == .Checkbox && checkbox_node.label == "Enabled" &&
		!app.checkbox_changed,
		"a normal checkbox description should expose checked-control semantics without adopting a value")
	testing.expect(t, slider_semantic_found && slider_node.role == .Slider && slider_node.label == "Gain" &&
		slider_node.has_numeric_value && slider_node.numeric_value == 0.5 && !app.slider_changed,
		"a normal slider description should expose its numeric semantics without reporting an interaction")
	testing.expect(t, button_semantic_found && button_node.role == .Button && button_node.label == "Search now",
		"icon_button should keep its accessible name while drawing a decorative icon")
	testing.expect(t, selected_button_found && selected_button_semantic_found &&
		selected_button_node.role == .Button && selected_button_node.label == "Selection tool" &&
		alicorn.semantic_states_has(selected_button_node.states, .Selected),
		"a controlled selected icon_button should preserve its name and expose selected state")

	change := alicorn.process_text_edit(&rt, app.field, alicorn.Text_Edit{.Insert, "!"})
	testing.expect(t, change.changed, "the named UI text field should accept committed text edits")
	alicorn.text_change_destroy(&rt, &change)
	alicorn.invalidate_root(&rt, "synchronize UI-owned text buffer")
	testing.expect(t, ui_authoring_test_frame(&rt, &app), "the controlled field should describe the committed edit")
	updated_field, updated_field_found := rt.semantic_entities[alicorn.semantic_visual_id(app.field)]
	testing.expect(t, updated_field_found && app.name^.text == "Alicorn!" &&
		updated_field.node.label == "Name" && updated_field.node.value == "Alicorn!" &&
		alicorn.semantic_actions_has(updated_field.node.actions, .Set_Text_Selection),
		"the wrapper should synchronize committed text while retaining the field's accessible name and selection action")
}

@(test)
test_bound_controls_write_only_after_real_user_interaction :: proc(t: ^testing.T) {
	rt := alicorn.new_runtime(alicorn.Rect{0, 0, 360, 280})
	defer alicorn.destroy_runtime(&rt)
	app := UI_Bound_Control_Test_App{gain=1.5}
	testing.expect(t, ui_bound_control_test_frame(&rt, &app), "the first bound-control frame should build")
	checkbox_id, _ := alicorn.node_by_key(&rt, "bound-enabled", .Checkbox)
	slider_id, _ := alicorn.node_by_key(&rt, "bound-gain", .Slider)
	testing.expect(t, !app.enabled && app.gain == 1.5 && !app.checkbox_changed && !app.slider_changed,
		"initial rendering must not mutate bound values, including when the slider range normalizes its display value")

	testing.expect(t, alicorn.focus(&rt, checkbox_id) && alicorn.activate_focused(&rt, .Space),
		"the retained checkbox should accept ordinary keyboard activation")
	alicorn.invalidate_root(&rt, "reconcile bound checkbox interaction")
	testing.expect(t, ui_bound_control_test_frame(&rt, &app), "an accepted checkbox activation should request a corrective description")
	testing.expect(t, rt.activation_node == 0,
		"the bound checkbox description should consume its retained one-shot activation")
	consumed_by_checkbox := false
	checkbox_node, checkbox_node_found := rt.nodes[checkbox_id]
	if checkbox_node_found { consumed_by_checkbox = checkbox_node.last_consumed_activation == rt.activation_sequence }
	testing.expect(t, consumed_by_checkbox && app.enabled && app.checkbox_changed,
		"the bound checkbox should consume its one-shot activation and adopt the new application value")

	slider := rt.nodes[slider_id]
	slider.control_pending = true
	slider.control_pending_value = 0.7
	rt.nodes[slider_id] = slider
	alicorn.invalidate_root(&rt, "reconcile bound slider interaction")
	testing.expect(t, ui_bound_control_test_frame(&rt, &app), "a pending slider value should request a corrective description")
	testing.expect(t, app.gain == 0.7 && app.slider_changed,
		"a real pending slider interaction should be adopted by the bound wrapper")
}

@(test)
test_unkeyed_controls_keep_application_callsite_identity :: proc(t: ^testing.T) {
	rt := alicorn.new_runtime(alicorn.Rect{0, 0, 240, 120})
	defer alicorn.destroy_runtime(&rt)
	first := false
	second := true
	ctx, build := alicorn.begin_frame(&rt)
	if !build { testing.expect(t, false); return }
	alicorn.container_begin(&ctx, .Root, key="callsite-identity-root", style=alicorn.layout_style(.Column, width=240, height=120))
	_ = checkbox(&ctx, "First", &first)
	_ = checkbox(&ctx, "Second", &second)
	alicorn.container_end(&ctx)
	alicorn.end_frame(&ctx)
	first_id, second_id: Node_ID
	for id in rt.order {
		if node, found := rt.nodes[id]; found && node.kind == .Checkbox {
			if node.label == "First" { first_id = id }
			if node.label == "Second" { second_id = id }
		}
	}
	first_found, second_found := first_id != 0, second_id != 0
	testing.expect(t, first_found && second_found && first_id != second_id,
		"static controls at distinct application call sites should not require explicit keys")
}

@(test)
test_explicit_keys_preserve_identity_through_a_shared_wrapper_and_reorder :: proc(t: ^testing.T) {
	rt := alicorn.new_runtime(alicorn.Rect{0, 0, 240, 120})
	defer alicorn.destroy_runtime(&rt)
	first, second := false, true
	for pass in 0..<2 {
		if pass > 0 { alicorn.invalidate_root(&rt, "reorder repeated keyed controls") }
		ctx, build := alicorn.begin_frame(&rt)
		if !build { testing.expect(t, false, "reordered repeated controls should be described"); return }
		alicorn.container_begin(&ctx, .Root, key="repeated-checkbox-root", style=alicorn.layout_style(.Column, width=240, height=120))
		if pass == 0 {
			_ = ui_repeated_checkbox(&ctx, "First", &first, "record-1")
			_ = ui_repeated_checkbox(&ctx, "Second", &second, "record-2")
		} else {
			_ = ui_repeated_checkbox(&ctx, "Second", &second, "record-2")
			_ = ui_repeated_checkbox(&ctx, "First", &first, "record-1")
		}
		alicorn.container_end(&ctx)
		alicorn.end_frame(&ctx)
	}
	first_id, first_found := alicorn.node_by_key(&rt, "record-1", .Checkbox)
	second_id, second_found := alicorn.node_by_key(&rt, "record-2", .Checkbox)
	testing.expect(t, first_found && second_found && first_id != second_id &&
		rt.nodes[first_id].label == "First" && rt.nodes[first_id].paint_value == 0 &&
		rt.nodes[second_id].label == "Second" && rt.nodes[second_id].paint_value == 1,
		"explicit data keys must survive the same helper call site being reordered")
}

@(test)
test_panel_overflow_keeps_surface_and_children :: proc(t: ^testing.T) {
	rt := alicorn.new_runtime(alicorn.Rect{0,0,160,140})
	defer alicorn.destroy_runtime(&rt)
	describe := proc(rt: ^alicorn.Runtime, mode: Overflow, explicit: bool) -> (alicorn.Node_ID, alicorn.Node_ID) {
		alicorn.invalidate_root(rt, "panel overflow")
		ctx, _ := alicorn.begin_frame(rt)
		alicorn.container_begin(&ctx, .Root, key="root", style=alicorn.layout_style(.Column))
		child := proc(ctx: ^UI) -> Node_ID {
			id := alicorn.container_begin(ctx, .Container, key="child", style=alicorn.layout_style(width=210, height=180))
			alicorn.container_end(ctx)
			return id
		}
		id, child_id: Node_ID
		if explicit {
			scope, ok := panel_begin(&ctx, key="panel", height=100, padding=8, radius=12, overflow=mode, loc=OVERFLOW_COLUMN_SITE)
			if ok { id = scope.node; child_id = child(&ctx) }
			panel_end(&ctx, scope)
		} else if panel(&ctx, key="panel", height=100, padding=8, radius=12, overflow=mode, loc=OVERFLOW_COLUMN_SITE) {
			id = current_container(&ctx)
			child_id = child(&ctx)
		}
		alicorn.container_end(&ctx)
		alicorn.end_frame(&ctx)
		return id, child_id
	}
	id, child := describe(&rt, .Scroll_Both, false)
	if !testing.expect(t, id != 0 && child != 0 && !rt.hard_error) { return }
	n := rt.nodes[id]
	testing.expect(t, n.kind == .Scroll_Region && n.has_semantic_surface && len(n.children) == 1)
	surface, found := rt.semantic_surfaces[id]
	testing.expect(t, found && surface.shape.kind == .Rounded_Rectangle && surface.shape.corner_radius == 12)
	testing.expect_value(t, n.scroll_content_width, f32(210))
	testing.expect_value(t, n.scroll_content_height, f32(180))
	testing.expect(t, n.scrollbar_horizontal_visible && n.scrollbar_vertical_visible)
	_ = alicorn.scroll_region_set_offset(&rt, id, 30)
	_ = alicorn.scroll_region_set_offset_x(&rt, id, 20)
	id2, child2 := describe(&rt, .Scroll_Y, true)
	testing.expect(t, id == id2 && child == child2)
	testing.expect_value(t, rt.nodes[id].scroll_offset_y, f32(30))
	testing.expect_value(t, rt.nodes[id].scroll_offset_x, f32(0))
	id2, child2 = describe(&rt, .Visible, false)
	testing.expect(t, id == id2 && child == child2 && rt.nodes[id].kind == .Container && rt.nodes[id].has_semantic_surface)
	id2, child2 = describe(&rt, .Scroll_Both, true)
	testing.expect(t, id == id2 && child == child2)
	testing.expect_value(t, rt.nodes[id].scroll_offset_y, f32(0))
}

@(test)
test_panel_all_overflow_modes :: proc(t: ^testing.T) {
	for mode in ( [6]Overflow{.Default, .Visible, .Clip, .Scroll_X, .Scroll_Y, .Scroll_Both} ) {
		rt := alicorn.new_runtime(alicorn.Rect{0, 0, 120, 100})
		ctx, _ := alicorn.begin_frame(&rt)
		alicorn.container_begin(&ctx, .Root, key="root", style=alicorn.layout_style(.Column))
		id: Node_ID
		if panel(&ctx, key="panel", height=80, radius=12, overflow=mode) {
			id = current_container(&ctx)
			alicorn.container_begin(&ctx, .Container, key="wide", style=alicorn.layout_style(width=200, height=160))
			alicorn.container_end(&ctx)
		}
		alicorn.container_end(&ctx)
		alicorn.end_frame(&ctx)
		if !testing.expect(t, id != 0 && !rt.hard_error) { alicorn.destroy_runtime(&rt); return }
		n := rt.nodes[id]
		scroll := mode == .Scroll_X || mode == .Scroll_Y || mode == .Scroll_Both
		testing.expect_value(t, n.has_semantic_surface, true)
		testing.expect_value(t, n.kind == .Scroll_Region, scroll)
		testing.expect_value(t, n.style.clip, mode != .Default && mode != .Visible)
		if scroll {
			testing.expect_value(t, n.scrollbar_horizontal_visible, mode == .Scroll_X || mode == .Scroll_Both)
			testing.expect_value(t, n.scrollbar_vertical_visible, mode == .Scroll_Y || mode == .Scroll_Both)
		}
		alicorn.destroy_runtime(&rt)
	}
}
