package main

import "core:fmt"
import "core:testing"
import "core:time"
import alicorn "alicorn:runtime"
import testui "alicorn:testui"
import ui "alicorn:ui"

GALLERY_SCROLL_PERF_SAMPLES :: 96

Gallery_Scroll_Perf :: struct {
	latencies: [GALLERY_SCROLL_PERF_SAMPLES]i64,
	descriptions: u64,
	reconcile: u64,
	measure: u64,
	layout: u64,
	paint: u64,
	composition: u64,
	text_shape: u64,
	max_reconcile: u64,
	moved_steps: int,
}

gallery_scroll_perf_sort :: proc(values: []i64) {
	for index in 1..<len(values) {
		value := values[index]
		position := index-1
		for position >= 0 && values[position] > value {
			values[position+1] = values[position]
			position -= 1
		}
		values[position+1] = value
	}
}

gallery_scroll_perf_percentile :: proc(values: []i64, percent: int) -> i64 {
	if len(values) == 0 { return 0 }
	index := (len(values)*percent+99)/100-1
	if index < 0 { index = 0 }
	if index >= len(values) { index = len(values)-1 }
	return values[index]
}

gallery_compact_viewport_check :: proc(
	t: ^testing.T,
	width, height: int,
	expect_section_picker, expect_two_columns: bool,
) -> bool {
	app, app_ok := gallery_interaction_test_app(.Motion)
	if !testing.expect(t, app_ok, "the gallery fixture should initialize its text buffer") { return false }
	defer ui.text_buffer_destroy(&app.name)

	handle, status := testui.open_host(
		&app,
		render,
		width=width,
		height=height,
		initialize=gallery_interaction_test_initialize,
		render_overlays=gallery_render_overlays,
	)
	if !testing.expect(t, status == .Ok, "TestUI should render the Motion & themes section") { return false }
	defer testui.close(&handle)
	defer gallery_stop(&app)

	header_id, header_found := alicorn.node_by_key(
		handle.runtime,
		alicorn.key_string("gallery-header"),
		.Container,
	)
	if !testing.expect(t, header_found, "the compact Gallery header should have retained geometry") { return false }
	header := handle.runtime.nodes[header_id]
	compact_shell := f32(width) < GALLERY_COMPACT_SHELL_WIDTH
	expected_header_height := f32(48) if compact_shell else 58
	if !testing.expect(t, header.bounds.h == expected_header_height,
		fmt.tprintf("the %s header should be %.0f units at %dpx, got %.1f",
			"top bar" if compact_shell else "sidebar", expected_header_height, width, header.bounds.h)) { return false }

	if expect_section_picker {
		_, picker_found := alicorn.node_by_key(
			handle.runtime,
			alicorn.key_string("gallery-section-select"),
			.Button,
		)
		if !testing.expect(t, picker_found, "very narrow windows should use the Section picker") { return false }
	} else {
		nav_id, nav_found := alicorn.node_by_key(
			handle.runtime,
			alicorn.key_string("gallery-nav"),
			.Container,
		)
		if !testing.expect(t, nav_found, "wider windows should retain the sidebar section list") { return false }
		nav := handle.runtime.nodes[nav_id]
		spec := gallery_spec(&app)
		expected_nav_height := f32(GALLERY_SECTION_COUNT)*spec.nav_item_height + f32(GALLERY_SECTION_COUNT-1)*GALLERY_NAV_GAP
		if !testing.expect(t, nav.bounds.h == expected_nav_height && nav.bounds.x+nav.bounds.w <= spec.nav_width,
			fmt.tprintf("the sidebar should list every section in its column, got %.1fx%.1f at x=%.1f",
				nav.bounds.w, nav.bounds.h, nav.bounds.x)) { return false }
		picker_id, picker_found := alicorn.node_by_key(handle.runtime, alicorn.key_string("gallery-treatment"), .Button)
		if !testing.expect(t, picker_found && handle.runtime.nodes[picker_id].bounds.y > nav.bounds.y+nav.bounds.h,
			"the treatment picker should sit below the section list") { return false }
	}

	columns_id, columns_found := alicorn.node_by_key(
		handle.runtime,
		alicorn.key_string("gallery-demo-columns"),
		.Container,
	)
	if !testing.expect(t, columns_found, "the selected section should retain its responsive column group") { return false }
	columns := handle.runtime.nodes[columns_id]
	want_direction := alicorn.Layout_Direction.Row if expect_two_columns else .Column
	if !testing.expect(t, columns.style.direction == want_direction,
		fmt.tprintf("%dpx width should select %v columns, got %v", width, want_direction, columns.style.direction)) { return false }
	if width == 420 || width == 900 {
		button_id, button_found := alicorn.node_by_key(handle.runtime, alicorn.key_string("accent-demo-button"), .Button)
		description_id, description_found := alicorn.node_by_key(handle.runtime,
			alicorn.key_string("themes-accent-description"), .Text)
		if !testing.expect(t, button_found && description_found,
			"the scoped-accent example should retain its control and responsive explanation") { return false }
		button := handle.runtime.nodes[button_id].bounds
		description := handle.runtime.nodes[description_id].bounds
		if width == 420 {
			if !testing.expect(t, description.y >= button.y+button.h-1,
				"the narrow accent explanation should wrap below its controls") { return false }
		} else {
			swatch_id, swatch_found := alicorn.node_by_key(handle.runtime,
				alicorn.key_string("accent-demo-swatch"), .Container)
			if !testing.expect(t, swatch_found, "the wide accent demo should retain its color swatch") { return false }
			swatch := handle.runtime.nodes[swatch_id].bounds
			if !testing.expect(t, description.x >= swatch.x+swatch.w-1,
				"the medium accent explanation should follow the control row without overlapping it") { return false }
		}
	}

	section_id, section_found := alicorn.node_by_key(
		handle.runtime,
		alicorn.key_u64(u64(int(Section.Motion)+1)),
		.Scroll_Region,
	)
	if !testing.expect(t, section_found, "the active section should have a retained scroll viewport") { return false }
	section := handle.runtime.nodes[section_id]
	viewport := section.scroll_viewport_bounds
	if !testing.expect(t, section.scroll_content_height > section.scroll_viewport_height,
		"short windows should scroll the complete section instead of clipping it") { return false }
	if !testing.expect(t,
		columns.bounds.x >= viewport.x-1 && columns.bounds.x+columns.bounds.w <= viewport.x+viewport.w+1,
		"the responsive columns should remain inside the section viewport") { return false }
	if width == 420 {
		accent_id, accent_found := alicorn.node_by_key(
			handle.runtime,
			alicorn.key_string("themes-accent"),
			.Container,
		)
		palette_id, palette_found := alicorn.node_by_key(
			handle.runtime,
			alicorn.key_string("themes-palette"),
			.Container,
		)
		if !testing.expect(t, accent_found && palette_found,
			"both Motion columns should remain described in the compact layout") { return false }
		accent := handle.runtime.nodes[accent_id].bounds
		palette := handle.runtime.nodes[palette_id].bounds
		if !testing.expect(t, palette.y >= accent.y+accent.h-1,
			"compact Motion cards should remain in vertical flow without overlapping") { return false }
		for node_id, node in handle.runtime.nodes {
			if node == nil || !node.active || node_id == section_id { continue }
			parent_id := node.parent
			inside_section := false
			for parent_id != 0 {
				if parent_id == section_id { inside_section = true; break }
				parent, parent_ok := handle.runtime.nodes[parent_id]
				if !parent_ok || parent == nil { break }
				parent_id = parent.parent
			}
			if !inside_section { continue }
			within_viewport := node.bounds.x >= viewport.x-1 &&
				node.bounds.x+node.bounds.w <= viewport.x+viewport.w+1
			if !testing.expect(t, within_viewport,
				fmt.tprintf("compact Motion node %q should stay within the horizontal viewport", node.label)) { return false }
		}
	}
	return true
}

gallery_measure_scroll :: proc(
	t: ^testing.T,
	section: Section,
	target_key: alicorn.UI_Key,
	width, height: int,
	label: string,
) -> (summary: Gallery_Scroll_Perf, ok: bool) {
	app, app_ok := gallery_interaction_test_app(section)
	if !testing.expect(t, app_ok, "the Gallery scroll fixture should initialize") { return summary, false }
	defer ui.text_buffer_destroy(&app.name)

	handle, status := testui.open_host(
		&app,
		render,
		width=width,
		height=height,
		initialize=gallery_interaction_test_initialize,
		render_overlays=gallery_render_overlays,
	)
	if !testing.expect(t, status == .Ok, "TestUI should render the scroll workload") { return summary, false }
	defer testui.close(&handle)
	defer gallery_stop(&app)

	region_id, region_found := alicorn.node_by_key(handle.runtime, target_key, .Scroll_Region)
	if !testing.expect(t, region_found, fmt.tprintf("%s scroll region should be present", label)) { return summary, false }
	region := handle.runtime.nodes[region_id]
	if !testing.expect(t, region.scroll_content_height > region.scroll_viewport_height,
		fmt.tprintf("%s workload should have scrollable content", label)) { return summary, false }
	viewport := region.scroll_viewport_bounds
	x := viewport.x+viewport.w*0.5
	y := viewport.y+viewport.h*0.5

	for _ in 0..<8 {
		status = testui.step(&handle, testui.Input{kind=.Scroll, scroll=alicorn.Scroll_Event{delta_y=-1, x=x, y=y}})
		if !testing.expect(t, status == .Ok, fmt.tprintf("%s warm-up scroll should settle", label)) {
			return summary, false
		}
	}

	previous_offset := alicorn.scroll_region_offset(handle.runtime, region_id)
	for index in 0..<GALLERY_SCROLL_PERF_SAMPLES {
		delta := f32(-1) if index%2 == 0 else 1
		started := time.now()
		status = testui.step(&handle, testui.Input{kind=.Scroll, scroll=alicorn.Scroll_Event{delta_y=delta, x=x, y=y}})
		summary.latencies[index] = i64(time.duration_nanoseconds(time.since(started)))
		if !testing.expect(t, status == .Ok, fmt.tprintf("%s measured scroll should settle", label)) {
			return summary, false
		}
		work := testui.last_turn(&handle).work
		current_offset := alicorn.scroll_region_offset(handle.runtime, region_id)
		if current_offset != previous_offset { summary.moved_steps += 1 }
		previous_offset = current_offset
		summary.descriptions += work.descriptions_emitted
		summary.reconcile += work.reconcile_nodes_visited
		summary.measure += work.measure_nodes_executed
		summary.layout += work.layout_nodes_visited
		summary.paint += work.paint_nodes_visited
		summary.composition += work.composition_nodes_visited
		summary.text_shape += work.text_shape_requests
		summary.max_reconcile = max(summary.max_reconcile, work.reconcile_nodes_visited)
	}
	gallery_scroll_perf_sort(summary.latencies[:])

	fmt.printf(
		"GALLERY_SCROLL_PERF workload=%s viewport=%dx%d samples=%d p50_ns=%d p95_ns=%d moved=%d descriptions=%d reconcile=%d max_reconcile=%d measure=%d layout=%d paint=%d composition=%d text_shape=%d\n",
		label, width, height, GALLERY_SCROLL_PERF_SAMPLES,
		gallery_scroll_perf_percentile(summary.latencies[:], 50),
		gallery_scroll_perf_percentile(summary.latencies[:], 95),
		summary.moved_steps,
		summary.descriptions, summary.reconcile, summary.max_reconcile,
		summary.measure, summary.layout, summary.paint, summary.composition, summary.text_shape,
	)
	if !testing.expect(t, summary.moved_steps >= GALLERY_SCROLL_PERF_SAMPLES/2,
		fmt.tprintf("%s should move through a majority of timed wheel events", label)) {
		return summary, false
	}
	return summary, true
}

@(test)
test_gallery_compact_layout_at_short_and_narrow_sizes :: proc(t: ^testing.T) {
	if !gallery_compact_viewport_check(t, 420, 480, true, false) { return }
	if !gallery_compact_viewport_check(t, 900, 610, false, false) { return }
	gallery_compact_viewport_check(t, 1170, 610, false, true)
}

@(test)
test_gallery_motion_and_virtual_list_scroll_performance :: proc(t: ^testing.T) {
	motion, motion_ok := gallery_measure_scroll(
		t,
		.Motion,
		alicorn.key_u64(u64(int(Section.Motion)+1)),
		1170,
		610,
		"motion-section",
	)
	if !motion_ok { return }
	// Scroll_Region currently invalidates the root so application descriptions
	// can update virtualized content. Record that work for this static section
	// as well; the timings and counters are a baseline, not a platform-sensitive
	// pass/fail budget.

	_, compact_motion_ok := gallery_measure_scroll(
		t,
		.Motion,
		alicorn.key_u64(u64(int(Section.Motion)+1)),
		420,
		480,
		"motion-section-compact",
	)
	if !compact_motion_ok { return }

	collections, collections_ok := gallery_measure_scroll(
		t,
		.Collections,
		alicorn.key_string("gallery-records"),
		520,
		610,
		"500-row-virtual-list",
	)
	if !collections_ok { return }
	testing.expect(t, collections.max_reconcile < GALLERY_RECORD_COUNT,
		"one virtual-list scroll should reconcile fewer nodes than the 500 logical rows")
}
