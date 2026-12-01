package main

import "core:fmt"
import "core:os"
import "core:time"
import alicorn "alicorn:runtime"

SAMPLES :: 15
DEPTHS :: [?]int{4, 8, 16, 32}
INITIAL_TEXT :: "Compact note"
EDIT_TEXT :: " This committed edit grows the wrapped note so retained natural height has to propagate through the complete nested composition."

Layout_Mode :: enum { Alternating, Row_Heavy }

Layout_Bench_Metrics :: struct {
	measure: u64,
	layout: u64,
	shapes: u64,
	reconcile: u64,
}

layout_bench_metrics :: proc(rt: ^alicorn.Runtime, before: alicorn.Frame_Stats) -> Layout_Bench_Metrics {
	return Layout_Bench_Metrics{
		measure=rt.stats.measure_nodes_executed-before.measure_nodes_executed,
		layout=rt.stats.layout_nodes_visited-before.layout_nodes_visited,
	shapes=rt.stats.text_shape_requests-before.text_shape_requests,
		reconcile=rt.stats.reconcile_nodes_visited-before.reconcile_nodes_visited,
	}
}

layout_bench_direction :: proc(mode: Layout_Mode, depth, level: int) -> alicorn.Layout_Direction {
	if mode == .Row_Heavy {
		if level == depth-1 { return .Column }
		return .Row
	}
	return .Column if level%2 == 0 else .Row
}

layout_bench_describe :: proc(
	rt: ^alicorn.Runtime,
	buffer: ^alicorn.Text_Field_Buffer,
	depth: int,
	mode: Layout_Mode,
) -> alicorn.Node_ID {
	ui, build := alicorn.begin_frame(rt)
	if !build { return 0 }
	alicorn.container_begin(&ui, .Root, key=alicorn.key_string("layout-composition-bench-root"),
		style=alicorn.layout_style(.Column, width=-1, height=800))
	alicorn.container_begin(&ui, .Container, key=alicorn.key_string("layout-composition-bench-fit-boundary"),
		style=alicorn.layout_style(.Column, width=-1, height=alicorn.LAYOUT_SIZE_FIT_CONTENT, padding=4, gap=2))
	for level in 0..<depth {
		direction := layout_bench_direction(mode, depth, level)
		parent_direction := alicorn.Layout_Direction.Column
		if level > 0 { parent_direction = layout_bench_direction(mode, depth, level-1) }
		grow: f32 = 0
		if parent_direction == .Row { grow = 1 }
		alicorn.container_begin(&ui, .Container, key=alicorn.key_pair(u64(level+1), 0xC0240),
			style=alicorn.layout_style(direction, width=-1, height=-1, grow=grow, padding=1, gap=1))
	}
	field_grow: f32 = 0
	if layout_bench_direction(mode, depth, depth-1) == .Row { field_grow = 1 }
	field := alicorn.text_field_controlled(&ui, buffer,
		key=alicorn.key_string("layout-composition-bench-field"),
		style=alicorn.layout_style(.Row, grow=field_grow, min_width=32),
		text_style=alicorn.Text_Style{overflow=.Wrap})
	for reverse in 0..<depth {
		level := depth-1-reverse
		direction := layout_bench_direction(mode, depth, level)
		width := f32(14)
		if direction == .Column { width = -1 }
		alicorn.container_begin(&ui, .Container, key=alicorn.key_pair(u64(level+1), 0x51DE),
			style=alicorn.layout_style(.Column, width=width, height=10))
		alicorn.container_end(&ui)
		alicorn.container_end(&ui)
	}
	alicorn.container_end(&ui)
	alicorn.container_end(&ui)
	alicorn.end_frame(&ui)
	return field.node
}

layout_bench_sort :: proc(values: []i64) {
	for index in 1..<len(values) {
		value := values[index]
		cursor := index
		for cursor > 0 && values[cursor-1] > value {
			values[cursor] = values[cursor-1]
			cursor -= 1
		}
		values[cursor] = value
	}
}

layout_bench_percentile :: proc(values: []i64, percent: int) -> i64 {
	if len(values) == 0 { return 0 }
	index := (len(values)*percent+99)/100-1
	index = min(max(index, 0), len(values)-1)
	return values[index]
}

layout_bench_case :: proc(mode: Layout_Mode, depth, sample_count: int) {
	initial_samples: [SAMPLES]i64
	edit_samples: [SAMPLES]i64
	resize_samples: [SAMPLES]i64
	last_initial, last_edit, last_resize: Layout_Bench_Metrics
	max_settled_measure: u64 = 0
	max_settled_layout: u64 = 0
	node_count := 0

	for sample in 0..<sample_count {
		rt := alicorn.new_runtime(alicorn.Rect{0, 0, 720, 800})
		rt.root_text_scale = 1.35
		if !alicorn.text_engine_load_font(&rt.text_engine,
			#load("../../assets/fonts/AtkinsonHyperlegibleNext-Variable.ttf")) {
			fmt.eprintln("layout composition benchmark could not load its fixture font")
			os.exit(1)
		}
		buffer, buffer_ok := alicorn.text_field_buffer_init(INITIAL_TEXT, rt.persistent_allocator)
		if !buffer_ok { fmt.eprintln("layout composition benchmark buffer allocation failed"); os.exit(1) }
		before := rt.stats
		started := time.now()
		field := layout_bench_describe(&rt, &buffer, depth, mode)
		initial_samples[sample] = time.duration_nanoseconds(time.since(started))
		last_initial = layout_bench_metrics(&rt, before)
		if field == 0 || rt.diagnostic != "" {
			fmt.eprintln("layout composition benchmark initial description failed", mode, depth, rt.diagnostic)
			os.exit(1)
		}
		node_count = len(rt.order)

		before = rt.stats
		started = time.now()
		if !alicorn.focus(&rt, field) || !alicorn.set_text_caret(&rt, field, len(buffer.text)) {
			fmt.eprintln("layout composition benchmark could not prepare retained text edit", mode, depth)
			os.exit(1)
		}
		change := alicorn.process_text_edit(&rt, field, alicorn.Text_Edit{.Insert, EDIT_TEXT})
		if !change.changed { fmt.eprintln("layout composition benchmark edit was not accepted", mode, depth); os.exit(1) }
		alicorn.text_change_destroy(&rt, &change)
		if layout_bench_describe(&rt, &buffer, depth, mode) != field {
			fmt.eprintln("layout composition benchmark edit lost retained identity", mode, depth)
			os.exit(1)
		}
		edit_samples[sample] = time.duration_nanoseconds(time.since(started))
		last_edit = layout_bench_metrics(&rt, before)

		before = rt.stats
		started = time.now()
		rt.viewport = alicorn.Rect{0, 0, 520, 800}
		alicorn.invalidate_root(&rt, "layout composition benchmark width change")
		if layout_bench_describe(&rt, &buffer, depth, mode) != field {
			fmt.eprintln("layout composition benchmark resize lost retained identity", mode, depth)
			os.exit(1)
		}
		resize_samples[sample] = time.duration_nanoseconds(time.since(started))
		last_resize = layout_bench_metrics(&rt, before)

		before = rt.stats
		_, build := alicorn.begin_frame(&rt)
		if build {
			fmt.eprintln("layout composition benchmark settled frame unexpectedly requested a description", mode, depth)
			os.exit(1)
		}
		settled_measure := rt.stats.measure_nodes_executed-before.measure_nodes_executed
		settled_layout := rt.stats.layout_nodes_visited-before.layout_nodes_visited
		max_settled_measure = max(max_settled_measure, settled_measure)
		max_settled_layout = max(max_settled_layout, settled_layout)
		alicorn.text_field_buffer_destroy(&buffer)
		alicorn.destroy_runtime(&rt)
	}

	layout_bench_sort(initial_samples[:sample_count])
	layout_bench_sort(edit_samples[:sample_count])
	layout_bench_sort(resize_samples[:sample_count])
	fmt.println(
		"LAYOUT_COMPOSITION",
		"mode", mode,
		"depth", depth,
		"nodes", node_count,
		"samples", sample_count,
		"initial_ns_p50", layout_bench_percentile(initial_samples[:sample_count], 50),
		"initial_ns_p95", layout_bench_percentile(initial_samples[:sample_count], 95),
		"initial_ns_p99", layout_bench_percentile(initial_samples[:sample_count], 99),
		"edit_ns_p50", layout_bench_percentile(edit_samples[:sample_count], 50),
		"edit_ns_p95", layout_bench_percentile(edit_samples[:sample_count], 95),
		"edit_ns_p99", layout_bench_percentile(edit_samples[:sample_count], 99),
		"resize_ns_p50", layout_bench_percentile(resize_samples[:sample_count], 50),
		"resize_ns_p95", layout_bench_percentile(resize_samples[:sample_count], 95),
		"resize_ns_p99", layout_bench_percentile(resize_samples[:sample_count], 99),
		"initial_measure", last_initial.measure,
		"initial_layout", last_initial.layout,
		"edit_measure", last_edit.measure,
		"edit_layout", last_edit.layout,
		"edit_reconcile", last_edit.reconcile,
		"edit_shapes", last_edit.shapes,
		"resize_measure", last_resize.measure,
		"resize_layout", last_resize.layout,
		"settled_measure", max_settled_measure,
		"settled_layout", max_settled_layout,
	)
}

main :: proc() {
	for mode in Layout_Mode {
		for depth in DEPTHS {
			layout_bench_case(mode, depth, SAMPLES)
		}
	}
}
