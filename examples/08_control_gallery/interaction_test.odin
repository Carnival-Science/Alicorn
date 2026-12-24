package main

import "core:testing"
import "core:fmt"
import "core:mem"
import "core:strings"
import alicorn "alicorn:runtime"
import testui "alicorn:testui"
import ui "alicorn:ui"

gallery_interaction_test_app :: proc(section: Section) -> (app: App, ok: bool) {
	name, name_ok := ui.text_buffer("Alicorn")
	if !name_ok { return }
	app = App{
		name=name,
		section=section,
		gain=0.75,
		frequency=440,
		playhead_ms=GALLERY_WINDOW_MS*0.5,
		pad_x=0.62,
		pad_y=0.38,
		density_key=2,
		selected_record=41,
		record_count=GALLERY_RECORD_COUNT,
		selected_order=0,
		active_doc=0,
		motion_choice=0,
		kit_progress_value=64,
		kit_segmented_value=1,
		kit_radio_value=2,
		kit_component_radius=10,
		kit_notice_visible=true,
		typed_style_active=Gallery_Typed_Style{
			fill=alicorn.Color{0.30, 0.56, 0.82, 1},
			radius=6,
			button_height=36,
			font_size=14,
			padding=12,
			hover_duration_ms=180,
		},
		typed_style_draft=Gallery_Typed_Style{
			fill=alicorn.Color{0.30, 0.56, 0.82, 1},
			radius=6,
			button_height=36,
			font_size=14,
			padding=12,
			hover_duration_ms=180,
		},
		typed_style_generation=1,
		typed_style_provenance=gallery_typed_style_default_provenance(),
		theme_choice=.Ember,
		theme_choice_explicit=true,
		signal_preset=.Sine,
		playing=true,
		signal_show_grid=true,
		docs={
			{title="main.odin", open=true, dirty=true},
			{title="theme.json", open=true, dirty=false},
			{title="README.md", open=true, dirty=false},
		},
		order={
			{id=101, label="Oscillator"},
			{id=102, label="Filter"},
			{id=103, label="Drive"},
			{id=104, label="Delay"},
			{id=105, label="Output"},
		},
	}
	return app, true
}

gallery_interaction_test_initialize :: proc(data: rawptr, rt: ^alicorn.Runtime) {
	gallery_initialize(cast(^App)data, ui.Application_Context(rt))
}

gallery_interaction_split_divider_color :: proc(rt: ^alicorn.Runtime) -> (id: alicorn.Node_ID, color: alicorn.Color, found: bool) {
	if rt == nil { return }
	for candidate in rt.order {
		node, node_found := rt.nodes[candidate]
		if !node_found || node == nil || node.kind != .Split_Handle { continue }
		for command in node.paint {
			if surface, ok := command.payload.(alicorn.Surface_Paint); ok {
				return candidate, surface.fill, true
			}
		}
	}
	return
}

@(test)
test_gallery_split_divider_tracks_ember_paper_and_hardware_themes :: proc(t: ^testing.T) {
	app, app_ok := gallery_interaction_test_app(.Surfaces)
	if !testing.expect(t, app_ok, "the gallery surface fixture should initialize") { return }
	defer ui.text_buffer_destroy(&app.name)
	handle, status := testui.open_host(
		&app,
		render,
		width=1000,
		height=840,
		initialize=gallery_interaction_test_initialize,
		render_overlays=gallery_render_overlays,
	)
	if !testing.expect(t, status == .Ok, "TestUI should render the actual Gallery Surfaces section") { return }
	defer testui.close(&handle)
	defer gallery_stop(&app)

	choices := [3]Theme_Choice{.Ember, .Paper, .Hardware}
	treatments := [3]Treatment{.Ember, .Paper, .Hardware}
	colors: [3]alicorn.Color
	divider_id: alicorn.Node_ID = 0
	for choice, index in choices {
		if index > 0 {
			app.theme_choice = choice
			alicorn.invalidate_root(handle.runtime, "Gallery divider treatment acceptance")
			status = testui.step(&handle, testui.Input{kind=.Pointer, pointer=alicorn.Pointer_Event{kind=.Move, x=-40, y=-40}})
			if !testing.expect(t, status == .Ok, "switching the Gallery treatment should re-describe the current section") { return }
		}
		id, color, painted := gallery_interaction_split_divider_color(handle.runtime)
		if !testing.expect(t, painted, "the Gallery Surfaces page should retain its Split divider") { return }
		divider := handle.runtime.nodes[id]
		expected := alicorn.style_environment_color(handle.runtime, divider.style_environment, .Border)
		testing.expect(t, divider_id == 0 || divider_id == id,
			"changing a Gallery treatment should preserve the retained divider identity")
		testing.expect(t, divider.style_environment.theme == app.treatment_themes[treatments[index]] && color == expected,
			"the divider's default paint should follow the active treatment's Border role")
		if index > 0 {
			testing.expect(t, color != colors[index-1],
				"the Gallery's distinct treatments should visibly produce distinct divider colors")
		}
		divider_id = id
		colors[index] = color
	}
}

@(test)
test_gallery_narrow_layout_and_scroll_interactions :: proc(t: ^testing.T) {
	app, app_ok := gallery_interaction_test_app(.Collections)
	if !testing.expect(t, app_ok, "the gallery fixture should initialize its text buffer") { return }
	defer ui.text_buffer_destroy(&app.name)
	handle, status := testui.open_host(
		&app,
		render,
		width=720,
		height=800,
		initialize=gallery_interaction_test_initialize,
		render_overlays=gallery_render_overlays,
	)
	if !testing.expect(t, status == .Ok, "TestUI should render the actual Collections section") { return }
	defer testui.close(&handle)
	defer gallery_stop(&app)

	panel_keys := [4]string{
		"collections-records",
		"collections-scroll",
		"collections-documents",
		"collections-drag",
	}
	previous_bottom := f32(0)
	for key in panel_keys {
		id, found := alicorn.node_by_key(handle.runtime, alicorn.key_string(key), .Container)
		if !testing.expect(t, found, fmt.tprintf("every narrow-layout collection card should be retained: missing %s", key)) { return }
		node := handle.runtime.nodes[id]
		if previous_bottom > 0 {
			if !testing.expect(t, node.bounds.y >= previous_bottom-1,
				fmt.tprintf("stacked cards should not overlap at the narrow breakpoint: viewport=%.1f key=%s x=%.1f y=%.1f w=%.1f h=%.1f previous_bottom=%.1f",
					alicorn.viewport_bounds(handle.runtime).w, key, node.bounds.x, node.bounds.y, node.bounds.w, node.bounds.h, previous_bottom)) { return }
		}
		previous_bottom = node.bounds.y+node.bounds.h
	}
	columns_id, columns_found := alicorn.node_by_key(handle.runtime, alicorn.key_string("gallery-demo-columns"), .Container)
	if !testing.expect(t, columns_found && handle.runtime.nodes[columns_id].style.direction == .Column,
		"the gallery must select the stacked layout below its two-column breakpoint") { return }

	inner_id, found := alicorn.node_by_key(handle.runtime, alicorn.key_string("gallery-scroll-region"), .Scroll_Region)
	if !testing.expect(t, found, "the plain scroll example should be present") { return }
	inner := handle.runtime.nodes[inner_id]
	if !testing.expect(t, inner.scroll_content_height >= 22*22 && inner.scrollbar_vertical_visible,
		"the gallery's fully described scroll example should derive a usable extent") { return }
	first_line_id, first_line_found := alicorn.node_by_key(handle.runtime, alicorn.key_u64(900), .Text)
	if !testing.expect(t, first_line_found,
		"the first real gallery scroll row should have retained geometry") { return }
	first_line_y := handle.runtime.nodes[first_line_id].bounds.y
	if !testing.expect(t, alicorn.focus(handle.runtime, inner_id),
		"the gallery scroll region should accept keyboard focus") { return }
	status = testui.step(&handle, testui.Input{kind=.Key, key=.Down})
	if !testing.expect(t, status == .Ok && alicorn.scroll_region_offset(handle.runtime, inner_id) > 0,
		"Arrow Down should scroll the focused gallery region") { return }
	status = testui.step(&handle, testui.Input{kind=.Key, key=.Page_Down})
	if !testing.expect(t, status == .Ok && alicorn.scroll_region_offset(handle.runtime, inner_id) > 22,
		"Page Down should scroll the focused gallery region by a viewport") { return }
	status = testui.step(&handle, testui.Input{kind=.Key, key=.Home})
	if !testing.expect(t, status == .Ok && alicorn.scroll_region_offset(handle.runtime, inner_id) == 0,
		"Home should return the focused gallery region to its first line") { return }
	inner_viewport := inner.scroll_viewport_bounds
	status = testui.step(&handle, testui.Input{
		kind=.Scroll,
		scroll=alicorn.Scroll_Event{
			delta_y=-1,
			x=inner_viewport.x+inner_viewport.w*0.5,
			y=inner_viewport.y+inner_viewport.h*0.5,
		},
	})
	if !testing.expect(t, status == .Ok && alicorn.scroll_region_offset(handle.runtime, inner_id) > 0,
		"wheel input should move the gallery's nested scroll region") { return }
	inner = handle.runtime.nodes[inner_id]
	first_line := handle.runtime.nodes[first_line_id]
	if !testing.expect(t, first_line.bounds.y < first_line_y &&
		first_line.clip == inner.scroll_viewport_bounds,
		"wheel input should move the gallery's actual retained rows while its viewport stays fixed") { return }
	inner_thumb := inner.scrollbar_vertical_thumb
	inner_track := inner.scrollbar_vertical_track
	status = testui.step(&handle, testui.Input{kind=.Pointer, pointer=alicorn.Pointer_Event{
		kind=.Down,
		x=inner_thumb.x+inner_thumb.w*0.5,
		y=inner_thumb.y+inner_thumb.h*0.5,
		button=alicorn.POINTER_BUTTON_PRIMARY,
	}})
	if !testing.expect(t, status == .Ok, "the nested gallery scrollbar thumb should accept pointer input") { return }
	status = testui.step(&handle, testui.Input{kind=.Pointer, pointer=alicorn.Pointer_Event{
		kind=.Move,
		x=inner_thumb.x+inner_thumb.w*0.5,
		y=inner_track.y+inner_track.h-1,
	}})
	inner = handle.runtime.nodes[inner_id]
	first_line = handle.runtime.nodes[first_line_id]
	if !testing.expect(t, status == .Ok &&
		alicorn.scroll_region_offset(handle.runtime, inner_id) >= inner.scroll_content_height-inner.scroll_viewport_height-1,
		"dragging the actual gallery thumb should reach the final scroll rows") { return }
	if !testing.expect(t, first_line.bounds.y < first_line_y-(inner.scroll_content_height-inner.scroll_viewport_height)+1 &&
		first_line.clip == inner.scroll_viewport_bounds,
		"dragging the actual gallery thumb should move its retained rows to the end without moving the viewport") { return }
	_ = testui.step(&handle, testui.Input{kind=.Pointer, pointer=alicorn.Pointer_Event{
		kind=.Up,
		x=inner_thumb.x+inner_thumb.w*0.5,
		y=inner_track.y+inner_track.h-1,
		button=alicorn.POINTER_BUTTON_PRIMARY,
	}})
	outer_id, outer_found := alicorn.node_by_key(
		handle.runtime,
		alicorn.key_u64(u64(int(Section.Collections)+1)),
		.Scroll_Region,
	)
	outer, outer_node_found := handle.runtime.nodes[outer_id]
	if !testing.expect(t, outer_found && outer_node_found &&
		outer.scroll_content_height > outer.scroll_viewport_height,
		"the whole gallery section should be measured beyond its viewport") { return }
	outer_offset_before_nested_edge := alicorn.scroll_region_offset(handle.runtime, outer_id)
	status = testui.step(&handle, testui.Input{kind=.Scroll, scroll=alicorn.Scroll_Event{
		delta_y=-1,
		x=inner_viewport.x+inner_viewport.w*0.5,
		y=inner_viewport.y+inner_viewport.h*0.5,
	}})
	if !testing.expect(t, status == .Ok &&
		alicorn.scroll_region_offset(handle.runtime, inner_id) >= inner.scroll_content_height-inner.scroll_viewport_height-1 &&
		alicorn.scroll_region_offset(handle.runtime, outer_id) > outer_offset_before_nested_edge,
		"wheel input at the nested region's end should continue scrolling the gallery page") { return }

	outer_viewport := outer.scroll_viewport_bounds
	status = testui.step(&handle, testui.Input{
		kind=.Scroll,
		scroll=alicorn.Scroll_Event{
			delta_y=-1,
			x=outer_viewport.x+outer_viewport.w-8,
			y=outer_viewport.y+8,
		},
	})
	testing.expect(t, status == .Ok && alicorn.scroll_region_offset(handle.runtime, outer_id) > 0,
		"wheel input over ordinary section content should scroll the page")
}

@(test)
test_gallery_dialog_escape_restores_safe_focus :: proc(t: ^testing.T) {
	app, app_ok := gallery_interaction_test_app(.Overlays)
	if !testing.expect(t, app_ok, "the gallery fixture should initialize its text buffer") { return }
	defer ui.text_buffer_destroy(&app.name)
	handle, status := testui.open_host(
		&app,
		render,
		width=900,
		height=800,
		initialize=gallery_interaction_test_initialize,
		render_overlays=gallery_render_overlays,
	)
	if !testing.expect(t, status == .Ok, "TestUI should render the actual Overlays section") { return }
	defer testui.close(&handle)
	defer gallery_stop(&app)
	app.record_count = 3
	app.selected_record = 1

	opener := testui.find(&handle, testui.Query{
		role=.Button,
		name="Open confirmation dialog",
		match_role=true,
		match_name=true,
	})
	defer testui.destroy_find_result(&opener)
	if !testing.expect(t, opener.match == .Unique && opener.element.has_bounds,
		fmt.tprintf("the confirmation dialog trigger should exist with bounds, got %v status %v", opener.match, opener.status)) { return }
	opener_bounds := opener.element.bounds
	status = testui.click_at(&handle, opener_bounds.x+opener_bounds.w*0.5, opener_bounds.y+opener_bounds.h*0.5)
	if !testing.expect(t, status == .Ok && app.dialog_open,
		"clicking the real dialog trigger should open the modal") { return }

	dialog_id, dialog_found := alicorn.node_by_key(handle.runtime, alicorn.key_string("gallery-dialog"), .Container)
	if !testing.expect(t, dialog_found, "the confirmation panel should be described") { return }
	dialog := handle.runtime.nodes[dialog_id]
	testing.expectf(t, dialog.style.width == alicorn.LAYOUT_SIZE_FIT_CONTENT && dialog.style.height == alicorn.LAYOUT_SIZE_FIT_CONTENT &&
		dialog.style.max_width == 420 && dialog.bounds.w <= 420 && dialog.bounds.w > 200,
		"the dialog should take its content's width up to 420 and its content's height, got %v", dialog.bounds)

	cancel, cancel_found := alicorn.node_by_key(handle.runtime, alicorn.key_string("dialog-cancel"), .Button)
	if !testing.expect(t, cancel_found && alicorn.focused_node(handle.runtime) == cancel,
		"a destructive confirmation should place initial keyboard focus on Cancel") { return }
	status = testui.step(&handle, testui.Input{kind=.Key, key=.Escape})
	testing.expect(t, status == .Ok && !app.dialog_open,
		"Escape should dismiss the modal through its interaction scope")
	testing.expect(t, alicorn.focused_node(handle.runtime) == opener.element.visual_node,
		"dismissing the modal should restore focus to its opener")
	testing.expect(t, app.record_count == 3 && app.selected_record == 1,
		"Escape should cancel without changing the sample collection")

	status = testui.click_at(&handle, opener_bounds.x+opener_bounds.w*0.5, opener_bounds.y+opener_bounds.h*0.5)
	if !testing.expect(t, status == .Ok && app.dialog_open, "the same trigger should reopen the modal") { return }
	delete, delete_found := alicorn.node_by_key(handle.runtime, alicorn.key_string("dialog-delete"), .Button)
	if !testing.expect(t, delete_found, "the modal should expose its destructive action") { return }
	delete_bounds := handle.runtime.nodes[delete].bounds
	status = testui.click_at(&handle, delete_bounds.x+delete_bounds.w*0.5, delete_bounds.y+delete_bounds.h*0.5)
	testing.expect(t, status == .Ok && !app.dialog_open && app.record_count == 2 &&
		app.record_ids[0] == 0 && app.record_ids[1] == 2 && app.selected_record == 2,
		"confirming should remove the selected row, preserve remaining identities, and select the next row")
}

@(test)
test_gallery_alikit_controls_and_dialog :: proc(t: ^testing.T) {
	app, app_ok := gallery_interaction_test_app(.AliKit)
	if !testing.expect(t, app_ok, "the gallery fixture should initialize its text buffer") { return }
	defer ui.text_buffer_destroy(&app.name)
	handle, status := testui.open_host(
		&app,
		render,
		width=960,
		height=1400,
		initialize=gallery_interaction_test_initialize,
		render_overlays=gallery_render_overlays,
	)
	if !testing.expect(t, status == .Ok, "TestUI should render the actual AliKit section") { return }
	defer testui.close(&handle)
	defer gallery_stop(&app)

	spectrum := testui.find(&handle, testui.Query{
		role=.Tab,
		name="Spectrum",
		match_role=true,
		match_name=true,
	})
	defer testui.destroy_find_result(&spectrum)
	if !testing.expect(t, spectrum.match == .Unique && spectrum.element.has_bounds,
		"the AliKit Segmented Control should publish its live Spectrum tab") { return }
	status = testui.click_at(
		&handle,
		spectrum.element.bounds.x+spectrum.element.bounds.w*0.5,
		spectrum.element.bounds.y+spectrum.element.bounds.h*0.5,
	)
	if !testing.expect(t, status == .Ok && app.kit_segmented_value == 2,
		"activating a Segmented Control item should update application-owned selection") { return }

	studio := testui.find(&handle, testui.Query{
		role=.Radio_Button,
		name="Studio",
		match_role=true,
		match_name=true,
	})
	defer testui.destroy_find_result(&studio)
	if !testing.expect(t, studio.match == .Unique && studio.element.has_bounds,
		"the AliKit Radio Group should publish its live Studio option") { return }
	status = testui.click_at(
		&handle,
		studio.element.bounds.x+studio.element.bounds.w*0.5,
		studio.element.bounds.y+studio.element.bounds.h*0.5,
	)
	if !testing.expect(t, status == .Ok && app.kit_radio_value == 3,
		"activating a Radio Group option should update application-owned selection") { return }

	opener := testui.find(&handle, testui.Query{
		role=.Button,
		name="Review export settings",
		match_role=true,
		match_name=true,
	})
	defer testui.destroy_find_result(&opener)
	if !testing.expect(t, opener.match == .Unique && opener.element.has_bounds,
		"the AliKit Dialog trigger should be available") { return }
	status = testui.click_at(
		&handle,
		opener.element.bounds.x+opener.element.bounds.w*0.5,
		opener.element.bounds.y+opener.element.bounds.h*0.5,
	)
	if !testing.expect(t, status == .Ok && app.kit_dialog_state.open,
		fmt.tprintf("the AliKit Dialog should open from its actual trigger: status=%v open=%t bounds=(%.1f,%.1f,%.1f,%.1f) %s",
			status, app.kit_dialog_state.open,
			opener.element.bounds.x, opener.element.bounds.y,
			opener.element.bounds.w, opener.element.bounds.h, testui.last_turn_diagnostic(&handle))) { return }
	cancel, cancel_found := alicorn.node_by_key(handle.runtime, alicorn.key_string("alikit-dialog-cancel"), .Button)
	if !testing.expect(t, cancel_found && alicorn.focused_node(handle.runtime) == cancel,
		"the AliKit Dialog should place configured initial focus on Cancel") { return }
	status = testui.step(&handle, testui.Input{kind=.Key, key=.Escape})
	testing.expect(t, status == .Ok && !app.kit_dialog_state.open,
		"Escape should dismiss the AliKit Dialog")
	testing.expect(t, alicorn.focused_node(handle.runtime) == opener.element.visual_node,
		"Escape dismissal should restore focus to the Dialog trigger")
}

// Fills freed text with '#' and keeps it mapped, so reading it is visible.
@(private="file")
gallery_overwriting_allocator_proc :: proc(
	data: rawptr, mode: mem.Allocator_Mode, size, alignment: int,
	old: rawptr, old_size: int, loc := #caller_location,
) -> ([]byte, mem.Allocator_Error) {
	backing := context.temp_allocator
	#partial switch mode {
	case .Alloc, .Alloc_Non_Zeroed:
		return backing.procedure(backing.data, mode, size, alignment, old, old_size, loc)
	case .Free:
		if old != nil { mem.set(old, '#', old_size) }
		return nil, nil
	}
	return nil, .Mode_Not_Implemented
}

// Revert replaces the name after its field was described, which frees the text
// that field was given (#323). The explicit policy keeps that one description
// on screen instead of correcting it.
@(test)
test_gallery_revert_does_not_show_freed_text :: proc(t: ^testing.T) {
	app, app_ok := gallery_interaction_test_app(.Controls)
	if !testing.expect(t, app_ok) { return }
	ui.text_buffer_destroy(&app.name)
	app.name, _ = ui.text_buffer("Renamed", mem.Allocator{gallery_overwriting_allocator_proc, nil})
	defer ui.text_buffer_destroy(&app.name)
	handle, status := testui.open_host(
		&app,
		render,
		width=1000,
		height=840,
		initialize=gallery_interaction_test_initialize,
		render_overlays=gallery_render_overlays,
		interaction_update_policy=.Explicit,
		// The one description Explicit leaves behind is stale on purpose.
		check_stale=false,
	)
	if !testing.expect_value(t, status, testui.Status.Ok) { return }
	defer testui.close(&handle)
	defer gallery_stop(&app)

	revert := testui.find(&handle, testui.Query{role=.Button, name="Revert", match_role=true, match_name=true})
	defer testui.destroy_find_result(&revert)
	testing.expect_value(t, testui.click(&handle, &revert.element), testui.Status.Ok)
	testing.expect_value(t, app.name.text, "Alicorn")
	for _, node in handle.runtime.nodes {
		testing.expectf(t, !strings.contains(node.text, "###") && !strings.contains(node.label, "###"),
			"%v shows freed text %q", node.kind, node.text)
	}
}
