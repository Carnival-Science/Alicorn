#+build !js

package alicorn

import "core:fmt"
import "core:testing"

// Issue #276: cross-axis stretch inside fit-content Rows, and content-sized
// width (LAYOUT_SIZE_FIT_CONTENT width) for Row and Column Containers. Every
// retained step is compared with a fresh runtime describing the same tree.

FIT_STRETCH_WIDTH_FONT :: #load("../assets/fonts/AtkinsonHyperlegibleNext-Variable.ttf")

fit_test_runtime :: proc(width: f32 = 480, height: f32 = 400) -> Runtime {
	rt := new_runtime(Rect{0, 0, width, height})
	_ = text_engine_load_font(&rt.text_engine, FIT_STRETCH_WIDTH_FONT)
	return rt
}

fit_test_box :: proc(ui: ^UI, key: string, width, height: f32, grow: f32 = 0) -> Node_ID {
	id := container_begin(ui, .Container, key=key_string(key), style=layout_style(.Column, width=width, height=height, grow=grow))
	container_end(ui)
	return id
}

// ---------------------------------------------------------------------------
// Stretch
// ---------------------------------------------------------------------------

Fit_Stretch_Nodes :: struct {
	row, tall, auto_short, fitted_short, stage_panel, stage, stage_fixed: Node_ID,
}

fit_stretch_describe :: proc(rt: ^Runtime, tall_height: f32, align: Align) -> Fit_Stretch_Nodes {
	invalidate_root(rt, "fit stretch fixture")
	ui, build := begin_frame(rt)
	if !build { return {} }
	ids: Fit_Stretch_Nodes
	container_begin(&ui, .Root, key=key_string("fit-stretch-root"), style=layout_style(.Column, width=480, height=400))
	ids.row = container_begin(&ui, .Container, key=key_string("fit-stretch-row"),
		style=layout_style(.Row, width=-1, height=LAYOUT_SIZE_FIT_CONTENT, padding=4, gap=8, align=align))
	ids.tall = container_begin(&ui, .Container, key=key_string("fit-stretch-tall"), style=layout_style(.Column, width=60))
	_ = fit_test_box(&ui, "fit-stretch-tall-content", 40, tall_height)
	container_end(&ui)
	ids.auto_short = container_begin(&ui, .Container, key=key_string("fit-stretch-auto"), style=layout_style(.Column, width=60))
	_ = fit_test_box(&ui, "fit-stretch-auto-content", 40, 30)
	container_end(&ui)
	ids.fitted_short = container_begin(&ui, .Container, key=key_string("fit-stretch-fitted"),
		style=layout_style(.Column, width=60, height=LAYOUT_SIZE_FIT_CONTENT))
	_ = fit_test_box(&ui, "fit-stretch-fitted-content", 40, 30)
	container_end(&ui)
	// A stretched panel distributes its extra height to a growing child.
	ids.stage_panel = container_begin(&ui, .Container, key=key_string("fit-stretch-stage-panel"), style=layout_style(.Column, width=60))
	ids.stage_fixed = fit_test_box(&ui, "fit-stretch-stage-heading", 40, 20)
	ids.stage = fit_test_box(&ui, "fit-stretch-stage", 40, -1, grow=1)
	container_end(&ui)
	container_end(&ui)
	container_end(&ui)
	end_frame(&ui)
	return ids
}

@(test)
test_fit_content_row_stretches_auto_height_containers :: proc(t: ^testing.T) {
	rt := fit_test_runtime()
	defer destroy_runtime(&rt)
	for tall in ([3]f32{100, 160, 60}) {
		ids := fit_stretch_describe(&rt, tall, .Stretch)
		row := rt.nodes[ids.row].bounds
		testing.expectf(t, row.h == tall+8, "the Row should fit its tallest child (%.0f), got %.2f", tall+8, row.h)
		testing.expectf(t, rt.nodes[ids.tall].bounds.h == tall && rt.nodes[ids.auto_short].bounds.h == tall,
			"an auto-height Container should stretch to the Row's height %.0f, got %.2f", tall, rt.nodes[ids.auto_short].bounds.h)
		testing.expectf(t, rt.nodes[ids.fitted_short].bounds.h == 30,
			"an explicit fit-content child should hug its content, got %.2f", rt.nodes[ids.fitted_short].bounds.h)
		testing.expectf(t, rt.nodes[ids.stage_panel].bounds.h == tall && rt.nodes[ids.stage].bounds.h == tall-20,
			"a grow child should take the stretched panel's extra height (%.0f), got %.2f", tall-20, rt.nodes[ids.stage].bounds.h)

		fresh := fit_test_runtime()
		_ = fit_stretch_describe(&fresh, tall, .Stretch)
		testing.expectf(t, layout_composition_test_geometry_matches(&rt, &fresh),
			"stretch with a %.0f-unit tall child must match a fresh runtime", tall)
		destroy_runtime(&fresh)
	}
}

@(test)
test_fit_content_row_without_stretch_keeps_natural_heights :: proc(t: ^testing.T) {
	rt := fit_test_runtime()
	defer destroy_runtime(&rt)
	ids := fit_stretch_describe(&rt, 100, .Start)
	testing.expectf(t, rt.nodes[ids.auto_short].bounds.h == 30 && rt.nodes[ids.stage_panel].bounds.h == 20,
		"a Start-aligned Row should keep natural heights, got %.2f and %.2f",
		rt.nodes[ids.auto_short].bounds.h, rt.nodes[ids.stage_panel].bounds.h)
}

// ---------------------------------------------------------------------------
// Content-sized width
// ---------------------------------------------------------------------------

Fit_Width_Nodes :: struct {
	column, knob, caption_row, caption, second_row, second, positioned, row, row_text, grow: Node_ID,
}

Fit_Width_Options :: struct {
	caption: string,
	second: string,
	column_align: Align,
	max_width: f32,
	parent_width: f32,
}

fit_width_describe :: proc(rt: ^Runtime, options: Fit_Width_Options) -> Fit_Width_Nodes {
	invalidate_root(rt, "fit width fixture")
	ui, build := begin_frame(rt)
	if !build { return {} }
	ids: Fit_Width_Nodes
	container_begin(&ui, .Root, key=key_string("fit-width-root"), style=layout_style(.Column, width=480, height=400, align=.Start))
	parent_width := options.parent_width if options.parent_width > 0 else 480
	container_begin(&ui, .Container, key=key_string("fit-width-parent"),
		style=layout_style(.Column, width=parent_width, height=LAYOUT_SIZE_FIT_CONTENT, align=.Start))
	// A knob column: a fixed control above centred captions. Its width is the
	// wider of the control and its captions.
	ids.column = container_begin(&ui, .Container, key=key_string("fit-width-column"), style=layout_style(.Column,
		width=LAYOUT_SIZE_FIT_CONTENT, height=LAYOUT_SIZE_FIT_CONTENT, max_width=options.max_width if options.max_width > 0 else -1,
		padding=4, gap=2, align=options.column_align))
	ids.knob = fit_test_box(&ui, "fit-width-knob", 50, 50)
	ids.caption_row = container_begin(&ui, .Container, key=key_string("fit-width-caption-row"),
		style=layout_style(.Row, height=LAYOUT_SIZE_FIT_CONTENT, justify=.Center))
	// compress_weight lets the caption shrink and wrap when the Column is
	// capped; a rigid Row child would keep its one-line width (Row policy).
	ids.caption = text(&ui, options.caption, key=key_string("fit-width-caption"),
		style=layout_style(compress_weight=1), text_style=Text_Style{overflow=.Wrap})
	container_end(&ui)
	ids.second_row = container_begin(&ui, .Container, key=key_string("fit-width-second-row"),
		style=layout_style(.Row, height=LAYOUT_SIZE_FIT_CONTENT, justify=.Center))
	ids.second = text(&ui, options.second, key=key_string("fit-width-second"))
	container_end(&ui)
	// Positioned children never contribute flow size.
	ids.positioned = text(&ui, "a very long positioned decoration that must not widen the column", key=key_string("fit-width-positioned"))
	_ = position_child(&ui, ids.positioned, positioned(0, 0))
	container_end(&ui)
	// A content-width Row beside a growing sibling, inside an ordinary Row.
	container_begin(&ui, .Container, key=key_string("fit-width-host-row"), style=layout_style(.Row, width=-1, height=40, gap=6))
	ids.row = container_begin(&ui, .Container, key=key_string("fit-width-row"),
		style=layout_style(.Row, width=LAYOUT_SIZE_FIT_CONTENT, height=-1, padding=3, gap=5))
	_ = fit_test_box(&ui, "fit-width-row-lead", 30, 20)
	ids.row_text = text(&ui, options.second, key=key_string("fit-width-row-text"))
	_ = fit_test_box(&ui, "fit-width-row-tail", 20, 20)
	container_end(&ui)
	ids.grow = fit_test_box(&ui, "fit-width-grow", -1, 20, grow=1)
	container_end(&ui)
	container_end(&ui)
	container_end(&ui)
	end_frame(&ui)
	return ids
}

fit_width_compare :: proc(t: ^testing.T, rt: ^Runtime, options: Fit_Width_Options, label: string) {
	fresh := fit_test_runtime()
	defer destroy_runtime(&fresh)
	_ = fit_width_describe(&fresh, options)
	if !testing.expectf(t, layout_composition_test_geometry_matches(rt, &fresh), "%s must match a fresh runtime", label) {
		for index in 0..<min(len(rt.order), len(fresh.order)) {
			a, b := rt.nodes[rt.order[index]], fresh.nodes[fresh.order[index]]
			if a.bounds != b.bounds {
				key, _ := node_identity_key(rt, a.id)
				fmt.printfln("  first mismatch %v: retained %v, fresh %v", key, a.bounds, b.bounds)
				break
			}
		}
	}
}

fit_text_width :: proc(rt: ^Runtime, id: Node_ID) -> f32 {
	info, _ := node_info(rt, id)
	return info.text_content_width
}

@(test)
test_fit_content_width_sizes_columns_and_rows_from_children :: proc(t: ^testing.T) {
	rt := fit_test_runtime()
	defer destroy_runtime(&rt)
	captions := [?]string{"Gain", "Frequency response", "0.75", "A considerably longer caption", "Hz"}
	for caption in captions {
		options := Fit_Width_Options{caption=caption, second="440 Hz", column_align=.Center}
		ids := fit_width_describe(&rt, options)
		label := fmt.tprintf("caption %q", caption)
		column := rt.nodes[ids.column].bounds
		caption_width := rt.nodes[ids.caption].bounds.w
		second_width := rt.nodes[ids.second].bounds.w
		natural := max(f32(50), caption_width, second_width)+8
		testing.expectf(t, abs(column.w-natural) < 0.01,
			"%s: the Column should be its widest child plus padding (%.2f), got %.2f", label, natural, column.w)
		testing.expectf(t, text_node_line_count(&rt, ids.caption) == 1, "%s: the caption should stay on one line", label)
		testing.expect(t, column.w < 300, "a positioned child must not widen the Column")

		// Centre alignment: auto-width Rows hug their text and are centred.
		row := rt.nodes[ids.caption_row].bounds
		testing.expectf(t, abs(row.w-caption_width) < 0.01 && abs((row.x+row.w*0.5)-(column.x+column.w*0.5)) < 0.51,
			"%s: the caption Row should hug its text and be centred in the Column (row %v, column %v)", label, row, column)

		// A content-width Row sums its children and gaps, and its grow sibling
		// takes the rest of the host Row.
		row_text := rt.nodes[ids.row_text].bounds.w
		expected_row := 30+row_text+20+2*5+2*3
		testing.expectf(t, abs(rt.nodes[ids.row].bounds.w-expected_row) < 0.01,
			"%s: the content-width Row should be %.2f wide, got %.2f", label, expected_row, rt.nodes[ids.row].bounds.w)
		testing.expectf(t, abs(rt.nodes[ids.grow].bounds.w-(480-expected_row-6)) < 0.01,
			"%s: the grow sibling should take the remaining width, got %.2f", label, rt.nodes[ids.grow].bounds.w)

		fit_width_compare(t, &rt, options, label)
	}
}

@(test)
test_fit_content_width_stretch_alignment_fills_to_the_widest_child :: proc(t: ^testing.T) {
	rt := fit_test_runtime()
	defer destroy_runtime(&rt)
	options := Fit_Width_Options{caption="A considerably longer caption", second="Hz", column_align=.Stretch}
	ids := fit_width_describe(&rt, options)
	column := rt.nodes[ids.column].bounds
	inner := column.w-8
	testing.expectf(t, abs(rt.nodes[ids.caption_row].bounds.w-inner) < 0.01 && abs(rt.nodes[ids.second_row].bounds.w-inner) < 0.01,
		"in a Stretch Column, auto-width Rows should fill the Column's natural width %.2f (got %.2f and %.2f)",
		inner, rt.nodes[ids.caption_row].bounds.w, rt.nodes[ids.second_row].bounds.w)
	testing.expectf(t, rt.nodes[ids.knob].bounds.w == 50, "an explicit width stays authored, got %.2f", rt.nodes[ids.knob].bounds.w)
	fit_width_compare(t, &rt, options, "stretch alignment")
}

@(test)
test_fit_content_width_is_capped_by_max_width_and_the_parent :: proc(t: ^testing.T) {
	rt := fit_test_runtime()
	defer destroy_runtime(&rt)
	long := "This caption is much wider than either the authored maximum or the parent allows"
	for options in ([2]Fit_Width_Options{
		{caption=long, second="440 Hz", column_align=.Center, max_width=120},
		{caption=long, second="440 Hz", column_align=.Center, parent_width=140},
	}) {
		ids := fit_width_describe(&rt, options)
		limit := options.max_width if options.max_width > 0 else options.parent_width
		label := fmt.tprintf("limit %.0f", limit)
		column := rt.nodes[ids.column].bounds
		testing.expectf(t, column.w <= limit+0.01, "%s: the Column should not exceed %.0f, got %.2f", label, limit, column.w)
		testing.expectf(t, text_node_line_count(&rt, ids.caption) > 1, "%s: a capped caption should wrap", label)
		testing.expectf(t, rt.nodes[ids.caption].bounds.w <= column.w-8+0.01,
			"%s: the wrapped caption should fit inside the Column, got %.2f", label, rt.nodes[ids.caption].bounds.w)
		fit_width_compare(t, &rt, options, label)
	}
}

@(test)
test_fit_content_width_tracks_retained_text_changes_and_settles :: proc(t: ^testing.T) {
	rt := fit_test_runtime()
	defer destroy_runtime(&rt)
	values := [?]string{"0.75", "1040 Hz", "7", "a much longer value 1760 Hz", "440 Hz", "5"}
	for value in values {
		options := Fit_Width_Options{caption="Gain", second=value, column_align=.Center}
		_ = fit_width_describe(&rt, options)
		fit_width_compare(t, &rt, options, fmt.tprintf("second caption %q", value))
	}
	// An identical description reuses every measurement.
	before := rt.stats
	_ = fit_width_describe(&rt, Fit_Width_Options{caption="Gain", second="5", column_align=.Center})
	testing.expectf(t, rt.stats.measure_nodes_executed == before.measure_nodes_executed,
		"an unchanged content-width tree should not remeasure, executed %d",
		rt.stats.measure_nodes_executed-before.measure_nodes_executed)
}

// ---------------------------------------------------------------------------
// Width caps by parent direction
// ---------------------------------------------------------------------------

Fit_Cap_Policy :: enum { Rigid, Grow, Compress }

FIT_CAP_CAPTION :: "A caption that is far wider than the narrow parent it sits in"

// A narrow (120-unit) parent holding one content-width Column whose only flow
// child is a wrapping caption.
fit_cap_describe :: proc(rt: ^Runtime, parent_direction: Layout_Direction, policy: Fit_Cap_Policy, caption: string) -> (parent, column, text_id: Node_ID) {
	invalidate_root(rt, "fit width cap fixture")
	ui, build := begin_frame(rt)
	if !build { return }
	container_begin(&ui, .Root, key=key_string("fit-cap-root"), style=layout_style(.Column, width=480, height=400, align=.Start))
	parent = container_begin(&ui, .Container, key=key_string("fit-cap-parent"),
		style=layout_style(parent_direction, width=120, height=LAYOUT_SIZE_FIT_CONTENT, align=.Start))
	grow: f32 = 1 if policy == .Grow else 0
	compress: u8 = 1 if policy == .Compress else 0
	column = container_begin(&ui, .Container, key=key_string("fit-cap-column"), style=layout_style(.Column,
		width=LAYOUT_SIZE_FIT_CONTENT, height=LAYOUT_SIZE_FIT_CONTENT, padding=4, grow=grow, compress_weight=compress))
	text_id = text(&ui, caption, key=key_string("fit-cap-text"), text_style=Text_Style{overflow=.Wrap})
	container_end(&ui)
	container_end(&ui)
	container_end(&ui)
	end_frame(&ui)
	return
}

@(test)
test_fit_content_width_caps_follow_the_parent_direction :: proc(t: ^testing.T) {
	for direction in ([2]Layout_Direction{.Column, .Row}) {
		for policy in Fit_Cap_Policy {
			label := fmt.tprintf("%v parent, %v child", direction, policy)
			rt := fit_test_runtime()
			_, column, text_id := fit_cap_describe(&rt, direction, policy, FIT_CAP_CAPTION)
			width := rt.nodes[column].bounds.w
			lines := text_node_line_count(&rt, text_id)
			if direction == .Row && policy == .Rigid {
				// Alicorn's Row policy: a rigid child keeps its natural width.
				testing.expectf(t, width > 120 && lines == 1,
					"%s: a rigid Row child keeps its one-line natural width (got %.2f, %d lines)", label, width, lines)
			} else {
				testing.expectf(t, width <= 120.01 && lines > 1,
					"%s: the content-width Column should fit the 120-unit parent and wrap (got %.2f, %d lines)", label, width, lines)
				testing.expectf(t, rt.nodes[text_id].bounds.w <= width-8+0.01,
					"%s: the caption should wrap inside the Column, got %.2f", label, rt.nodes[text_id].bounds.w)
			}
			// Uncapping, recapping, and uncapping again must match fresh runtimes.
			for caption in ([4]string{"Short", FIT_CAP_CAPTION, "Mid-length caption", FIT_CAP_CAPTION}) {
				_, _, _ = fit_cap_describe(&rt, direction, policy, caption)
				fresh := fit_test_runtime()
				_, _, _ = fit_cap_describe(&fresh, direction, policy, caption)
				testing.expectf(t, layout_composition_test_geometry_matches(&rt, &fresh),
					"%s, caption %q: retained geometry must match a fresh runtime", label, caption)
				destroy_runtime(&fresh)
			}
			destroy_runtime(&rt)
		}
	}
}

// The content-width pass asks for a text's natural (force-unbounded) width.
// That mode is not part of Measure_Cache_Key, so a result a Row measured
// unbounded while keeping a run it had wrapped (same text, same revision)
// must not satisfy it. Repeated capped-to-uncapped transitions with the same
// caption exercise exactly that, against a fresh runtime each time.
@(test)
test_fit_content_natural_width_is_not_served_from_a_wrapped_cache :: proc(t: ^testing.T) {
	rt := fit_test_runtime()
	defer destroy_runtime(&rt)
	caption := "A caption long enough to wrap whenever the parent is capped"
	widths := [?]f32{140, 0, 140, 0, 200, 0, 120, 0}
	for parent_width, step in widths {
		options := Fit_Width_Options{caption=caption, second="440 Hz", column_align=.Center, parent_width=parent_width}
		ids := fit_width_describe(&rt, options)
		label := fmt.tprintf("step %d, parent %.0f", step, parent_width if parent_width > 0 else 480)
		if parent_width == 0 {
			testing.expectf(t, text_node_line_count(&rt, ids.caption) == 1,
				"%s: uncapped, the caption should return to one line", label)
		} else {
			testing.expectf(t, text_node_line_count(&rt, ids.caption) > 1, "%s: capped, the caption should wrap", label)
		}
		fit_width_compare(t, &rt, options, label)
	}
}

// Direct check of measurement-mode equivalence. A bounded measure wraps the
// run; an ordinary unbounded measure then keeps that wrapped run (the parent
// pass owns wrapping) and stores it under unbounded constraints. A forced
// natural-width request with the same constraints and revision must still
// report the one-line width, exactly as a fresh runtime does.
@(test)
test_forced_natural_width_never_reuses_a_wrapped_unbounded_result :: proc(t: ^testing.T) {
	caption := "Natural width must ignore a run a parent wrapped"
	describe :: proc(rt: ^Runtime, caption: string) -> Node_ID {
		invalidate_root(rt, "natural width cache fixture")
		ui, build := begin_frame(rt)
		if !build { return 0 }
		container_begin(&ui, .Root, key=key_string("natural-cache-root"), style=layout_style(.Column, width=480, height=200))
		container_begin(&ui, .Container, key=key_string("natural-cache-row"), style=layout_style(.Row, width=-1, height=40))
		id := text(&ui, caption, key=key_string("natural-cache-text"), text_style=Text_Style{overflow=.Wrap})
		container_end(&ui)
		container_end(&ui)
		end_frame(&ui)
		return id
	}
	fresh := fit_test_runtime()
	defer destroy_runtime(&fresh)
	fresh_id := describe(&fresh, caption)
	unbounded := Layout_Constraints{width=layout_axis_constraint_normalize(0, -1), height=layout_axis_constraint_normalize(0, -1)}
	natural := layout_measure_node(&fresh, fresh.nodes[fresh_id], unbounded, force_unbounded_text_shape=true)

	rt := fit_test_runtime()
	defer destroy_runtime(&rt)
	id := describe(&rt, caption)
	node := rt.nodes[id]
	for round in 0..<3 {
		narrow := Layout_Constraints{width=layout_axis_constraint_normalize(90, 90), height=layout_axis_constraint_normalize(0, -1)}
		_ = layout_measure_node(&rt, node, narrow)
		testing.expectf(t, len(node.text_run.lines) > 1, "round %d: the narrow measure should wrap", round)
		kept := layout_measure_node(&rt, node, unbounded)
		when MEASURE_REQUEST_TRACE_ENABLED { Measure_Request_Trace_Reset(&rt) }
		forced := layout_measure_node(&rt, node, unbounded, force_unbounded_text_shape=true)
		when MEASURE_REQUEST_TRACE_ENABLED {
			events := Measure_Request_Trace_Events(&rt)
			testing.expect(t, len(events) == 1 && !events[0].Cache_Hit &&
				events[0].Miss_Reason == .Natural_Width_Shape,
				"a matching key with a wrapped run must report a natural-width shaping miss")
		}
		testing.expectf(t, forced.size == natural.size && len(node.text_run.lines) == 1,
			"round %d: a forced natural-width request must report the fresh natural size %v (one line), got %v (%d lines; the kept unbounded result was %v)",
			round, natural.size, forced.size, len(node.text_run.lines), kept.size)
		when MEASURE_REQUEST_TRACE_ENABLED {
			_ = layout_measure_node(&rt, node, narrow)
			Measure_Request_Trace_Reset(&rt)
			_ = layout_measure_node(&rt, node, unbounded, force_unbounded_text_shape=true)
			mismatch_events := Measure_Request_Trace_Events(&rt)
			testing.expect(t, len(mismatch_events) == 1 && !mismatch_events[0].Cache_Hit &&
				mismatch_events[0].Miss_Reason == .Constraints,
				"a different cache key must report the constraint mismatch, not a shaping-only miss")
		}
	}
}
