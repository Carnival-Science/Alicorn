package main

// Issue #265 Phase 2A slope and transition sweeps.
//
// Run with `--phase2-sweeps`. The default benchmark run is unchanged. These
// cases separate the clamped fit-content cost by shape and by mutation kind:
//
//   shape     breadth at fixed depth, depth at fixed node count, and
//             proportional depth/breadth growth (~64/256/1,024/4,096 nodes),
//             each measured for initial description, retained text edit,
//             and a 720 -> 520 width resize.
//   drag      a 20-unit step resize drag from 720 to 440 and back, so the
//             clamp threshold is crossed in both directions.
//   entry     cold clamp entry (first description already narrow), warmed
//             steady clamping (unchanged narrow re-description), and a text
//             edit while clamped.
//   scale     a text-scale change at fixed width, wide and clamped.
//
// Timings are CPU description time from fresh runtimes; the counters are
// deterministic per case. Timing and counters come from the same optimized
// build, which is not trace-instrumented.

import "core:fmt"
import "core:os"
import "core:time"
import alicorn "alicorn:runtime"

SWEEP_SAMPLES :: 9

Sweep_Shape :: struct {
	depth: int,
	breadth: int,
}

// layout_sweep_describe is layout_bench_describe with `breadth` fixed-height
// leaves inside every level's tail container. Leaves are fixed-height so they
// add realized children (signature child entries) without adding nested
// content-height scopes.
layout_sweep_describe :: proc(
	rt: ^alicorn.Runtime,
	buffer: ^alicorn.Text_Field_Buffer,
	shape: Sweep_Shape,
	mode: Layout_Mode,
) -> alicorn.Node_ID {
	ui, build := alicorn.begin_frame(rt)
	if !build { return 0 }
	depth := shape.depth
	alicorn.container_begin(&ui, .Root, key=alicorn.key_string("layout-sweep-root"),
		style=alicorn.layout_style(.Column, width=-1, height=800))
	alicorn.container_begin(&ui, .Container, key=alicorn.key_string("layout-sweep-fit-boundary"),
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
		key=alicorn.key_string("layout-sweep-field"),
		style=alicorn.layout_style(.Row, grow=field_grow, min_width=32),
		text_style=alicorn.Text_Style{overflow=.Wrap})
	for reverse in 0..<depth {
		level := depth-1-reverse
		direction := layout_bench_direction(mode, depth, level)
		width := f32(14)
		if direction == .Column { width = -1 }
		alicorn.container_begin(&ui, .Container, key=alicorn.key_pair(u64(level+1), 0x51DE),
			style=alicorn.layout_style(.Column, width=width, height=10))
		for leaf in 0..<shape.breadth {
			alicorn.container_begin(&ui, .Container, key=alicorn.key_pair(u64(level+1), u64(0x1EAF0000+leaf)),
				style=alicorn.layout_style(.Column, width=-1, height=2))
			alicorn.container_end(&ui)
		}
		alicorn.container_end(&ui)
		alicorn.container_end(&ui)
	}
	alicorn.container_end(&ui)
	alicorn.container_end(&ui)
	alicorn.end_frame(&ui)
	return field.node
}

layout_sweep_runtime :: proc(width: f32, buffer: ^alicorn.Text_Field_Buffer) -> alicorn.Runtime {
	rt := alicorn.new_runtime(alicorn.Rect{0, 0, width, 800})
	rt.root_text_scale = 1.35
	if !alicorn.text_engine_load_font(&rt.text_engine,
		#load("../../assets/fonts/AtkinsonHyperlegibleNext-Variable.ttf")) {
		fmt.eprintln("phase 2 sweep could not load its fixture font")
		os.exit(1)
	}
	ok: bool
	buffer^, ok = alicorn.text_field_buffer_init(INITIAL_TEXT, rt.persistent_allocator)
	if !ok { fmt.eprintln("phase 2 sweep buffer allocation failed"); os.exit(1) }
	return rt
}

layout_sweep_require :: proc(ok: bool, what: string, shape: Sweep_Shape, mode: Layout_Mode) {
	if ok { return }
	fmt.eprintln("phase 2 sweep failure:", what, mode, shape.depth, shape.breadth)
	os.exit(1)
}

layout_sweep_edit :: proc(rt: ^alicorn.Runtime, buffer: ^alicorn.Text_Field_Buffer, field: alicorn.Node_ID,
	shape: Sweep_Shape, mode: Layout_Mode) {
	layout_sweep_require(alicorn.focus(rt, field) && alicorn.set_text_caret(rt, field, len(buffer.text)),
		"could not prepare retained text edit", shape, mode)
	change := alicorn.process_text_edit(rt, field, alicorn.Text_Edit{.Insert, EDIT_TEXT})
	layout_sweep_require(change.changed, "edit was not accepted", shape, mode)
	alicorn.text_change_destroy(rt, &change)
	layout_sweep_require(layout_sweep_describe(rt, buffer, shape, mode) == field, "edit lost retained identity", shape, mode)
}

layout_sweep_resize :: proc(rt: ^alicorn.Runtime, buffer: ^alicorn.Text_Field_Buffer, field: alicorn.Node_ID,
	shape: Sweep_Shape, mode: Layout_Mode, width: f32) {
	rt.viewport = alicorn.Rect{0, 0, width, 800}
	alicorn.invalidate_root(rt, "phase 2 sweep width change")
	layout_sweep_require(layout_sweep_describe(rt, buffer, shape, mode) == field, "resize lost retained identity", shape, mode)
}

layout_sweep_settled :: proc(rt: ^alicorn.Runtime, shape: Sweep_Shape, mode: Layout_Mode) {
	before := rt.stats
	_, build := alicorn.begin_frame(rt)
	layout_sweep_require(!build && rt.stats.measure_nodes_executed == before.measure_nodes_executed,
		"settled frame performed description or measurement work", shape, mode)
}

layout_sweep_print_metrics :: proc(prefix: string, m: Layout_Bench_Metrics) {
	fmt.printf(" %s_measure=%d %s_signature_nodes=%d %s_signature_children=%d %s_scope_checks=%d",
		prefix, m.measure, prefix, m.signature_nodes, prefix, m.signature_children, prefix, m.content_scope_checks)
}

layout_sweep_print_timing :: proc(prefix: string, samples: []i64) {
	layout_bench_sort(samples)
	fmt.printf(" %s_p50_ns=%d %s_p95_ns=%d", prefix, layout_bench_percentile(samples, 50), prefix, layout_bench_percentile(samples, 95))
}

layout_sweep_shape_case :: proc(family: string, mode: Layout_Mode, shape: Sweep_Shape) {
	initial_samples, edit_samples, resize_samples: [SWEEP_SAMPLES]i64
	initial, edit, resize: Layout_Bench_Metrics
	nodes := 0
	for sample in 0..<SWEEP_SAMPLES {
		buffer: alicorn.Text_Field_Buffer
		rt := layout_sweep_runtime(720, &buffer)
		before := rt.stats
		started := time.now()
		field := layout_sweep_describe(&rt, &buffer, shape, mode)
		initial_samples[sample] = time.duration_nanoseconds(time.since(started))
		initial = layout_bench_metrics(&rt, before)
		layout_sweep_require(field != 0 && rt.diagnostic == "", "initial description failed", shape, mode)
		nodes = len(rt.order)

		before = rt.stats
		started = time.now()
		layout_sweep_edit(&rt, &buffer, field, shape, mode)
		edit_samples[sample] = time.duration_nanoseconds(time.since(started))
		edit = layout_bench_metrics(&rt, before)

		before = rt.stats
		started = time.now()
		layout_sweep_resize(&rt, &buffer, field, shape, mode, 520)
		resize_samples[sample] = time.duration_nanoseconds(time.since(started))
		resize = layout_bench_metrics(&rt, before)
		layout_sweep_settled(&rt, shape, mode)
		alicorn.text_field_buffer_destroy(&buffer)
		alicorn.destroy_runtime(&rt)
	}
	fmt.printf("PHASE2_SHAPE family=%s mode=%v depth=%d breadth=%d nodes=%d samples=%d",
		family, mode, shape.depth, shape.breadth, nodes, SWEEP_SAMPLES)
	layout_sweep_print_timing("initial", initial_samples[:])
	layout_sweep_print_timing("edit", edit_samples[:])
	layout_sweep_print_timing("resize", resize_samples[:])
	layout_sweep_print_metrics("initial", initial)
	layout_sweep_print_metrics("edit", edit)
	layout_sweep_print_metrics("resize", resize)
	fmt.println()
}

DRAG_STEPS :: 29 // 720 -> 440 by 20, then 440 -> 720 by 20 (14 + 1 + 14)

layout_sweep_drag_case :: proc(mode: Layout_Mode, depth: int) {
	shape := Sweep_Shape{depth=depth}
	widths: [DRAG_STEPS]f32
	for step in 0..<15 { widths[step] = 720-f32(step*20) }
	for step in 1..<15 { widths[14+step] = 440+f32(step*20) }
	samples: [DRAG_STEPS][SWEEP_SAMPLES]i64
	metrics: [DRAG_STEPS]Layout_Bench_Metrics
	for sample in 0..<SWEEP_SAMPLES {
		buffer: alicorn.Text_Field_Buffer
		rt := layout_sweep_runtime(720, &buffer)
		field := layout_sweep_describe(&rt, &buffer, shape, mode)
		layout_sweep_require(field != 0 && rt.diagnostic == "", "drag initial description failed", shape, mode)
		layout_sweep_edit(&rt, &buffer, field, shape, mode)
		for step in 0..<DRAG_STEPS {
			if step == 0 { continue } // 720 is the starting width
			before := rt.stats
			started := time.now()
			layout_sweep_resize(&rt, &buffer, field, shape, mode, widths[step])
			samples[step][sample] = time.duration_nanoseconds(time.since(started))
			metrics[step] = layout_bench_metrics(&rt, before)
		}
		layout_sweep_settled(&rt, shape, mode)
		alicorn.text_field_buffer_destroy(&buffer)
		alicorn.destroy_runtime(&rt)
	}
	for step in 1..<DRAG_STEPS {
		direction := "narrow" if step < 15 else "widen"
		fmt.printf("PHASE2_DRAG mode=%v depth=%d step=%d direction=%s from=%.0f to=%.0f samples=%d",
			mode, depth, step, direction, widths[step-1], widths[step], SWEEP_SAMPLES)
		layout_sweep_print_timing("resize", samples[step][:])
		layout_sweep_print_metrics("resize", metrics[step])
		fmt.println()
	}
}

layout_sweep_entry_case :: proc(mode: Layout_Mode, depth: int) {
	shape := Sweep_Shape{depth=depth}
	cold_samples, warm_samples, clamped_edit_samples, warm_entry_samples: [SWEEP_SAMPLES]i64
	cold, warm, clamped_edit, warm_entry: Layout_Bench_Metrics
	for sample in 0..<SWEEP_SAMPLES {
		// Cold clamp entry: the first description is already narrow.
		buffer: alicorn.Text_Field_Buffer
		rt := layout_sweep_runtime(520, &buffer)
		before := rt.stats
		started := time.now()
		field := layout_sweep_describe(&rt, &buffer, shape, mode)
		cold_samples[sample] = time.duration_nanoseconds(time.since(started))
		cold = layout_bench_metrics(&rt, before)
		layout_sweep_require(field != 0 && rt.diagnostic == "", "cold clamp description failed", shape, mode)

		// Warmed steady clamping: unchanged narrow re-description.
		before = rt.stats
		started = time.now()
		alicorn.invalidate_root(&rt, "phase 2 sweep unchanged clamped re-description")
		layout_sweep_require(layout_sweep_describe(&rt, &buffer, shape, mode) == field, "warm clamp lost identity", shape, mode)
		warm_samples[sample] = time.duration_nanoseconds(time.since(started))
		warm = layout_bench_metrics(&rt, before)

		// Intrinsic text growth while clamped.
		before = rt.stats
		started = time.now()
		layout_sweep_edit(&rt, &buffer, field, shape, mode)
		clamped_edit_samples[sample] = time.duration_nanoseconds(time.since(started))
		clamped_edit = layout_bench_metrics(&rt, before)
		layout_sweep_settled(&rt, shape, mode)
		alicorn.text_field_buffer_destroy(&buffer)
		alicorn.destroy_runtime(&rt)

		// Warm clamp entry for comparison: settle wide first, then narrow.
		rt = layout_sweep_runtime(720, &buffer)
		field = layout_sweep_describe(&rt, &buffer, shape, mode)
		layout_sweep_require(field != 0, "warm entry initial description failed", shape, mode)
		before = rt.stats
		started = time.now()
		layout_sweep_resize(&rt, &buffer, field, shape, mode, 520)
		warm_entry_samples[sample] = time.duration_nanoseconds(time.since(started))
		warm_entry = layout_bench_metrics(&rt, before)
		alicorn.text_field_buffer_destroy(&buffer)
		alicorn.destroy_runtime(&rt)
	}
	fmt.printf("PHASE2_ENTRY mode=%v depth=%d samples=%d", mode, depth, SWEEP_SAMPLES)
	layout_sweep_print_timing("cold_entry", cold_samples[:])
	layout_sweep_print_timing("warm_entry", warm_entry_samples[:])
	layout_sweep_print_timing("steady", warm_samples[:])
	layout_sweep_print_timing("clamped_edit", clamped_edit_samples[:])
	layout_sweep_print_metrics("cold_entry", cold)
	layout_sweep_print_metrics("warm_entry", warm_entry)
	layout_sweep_print_metrics("steady", warm)
	layout_sweep_print_metrics("clamped_edit", clamped_edit)
	fmt.println()
}

layout_sweep_scale_case :: proc(mode: Layout_Mode, depth: int, width: f32) {
	shape := Sweep_Shape{depth=depth}
	samples: [SWEEP_SAMPLES]i64
	metrics: Layout_Bench_Metrics
	for sample in 0..<SWEEP_SAMPLES {
		buffer: alicorn.Text_Field_Buffer
		rt := layout_sweep_runtime(width, &buffer)
		field := layout_sweep_describe(&rt, &buffer, shape, mode)
		layout_sweep_require(field != 0 && rt.diagnostic == "", "scale initial description failed", shape, mode)
		layout_sweep_edit(&rt, &buffer, field, shape, mode)
		before := rt.stats
		started := time.now()
		layout_sweep_require(alicorn.style_root_accessibility_observation_set(&rt,
			alicorn.Accessibility_Appearance_Observation{text_scale=1.6, text_scale_known=true}),
			"text-scale observation was rejected", shape, mode)
		layout_sweep_require(layout_sweep_describe(&rt, &buffer, shape, mode) == field, "text scale lost identity", shape, mode)
		samples[sample] = time.duration_nanoseconds(time.since(started))
		metrics = layout_bench_metrics(&rt, before)
		layout_sweep_settled(&rt, shape, mode)
		alicorn.text_field_buffer_destroy(&buffer)
		alicorn.destroy_runtime(&rt)
	}
	fmt.printf("PHASE2_SCALE mode=%v depth=%d width=%.0f text_scale=1.35->1.6 samples=%d", mode, depth, width, SWEEP_SAMPLES)
	layout_sweep_print_timing("scale", samples[:])
	layout_sweep_print_metrics("scale", metrics)
	fmt.println()
}

layout_phase2_sweeps_main :: proc() {
	for mode in Layout_Mode {
		// Breadth at fixed depth 16.
		for breadth in ([5]int{0, 4, 16, 64, 256}) {
			layout_sweep_shape_case("breadth_d16", mode, Sweep_Shape{depth=16, breadth=breadth})
		}
		// Depth at fixed ~1,024 nodes: depth*(breadth+2) ~= 1,024.
		for depth in ([5]int{4, 8, 16, 32, 64}) {
			layout_sweep_shape_case("depth_n1024", mode, Sweep_Shape{depth=depth, breadth=1024/depth-2})
		}
		// Proportional growth: depth ~= breadth ~= sqrt(nodes).
		proportional := [4]Sweep_Shape{{6, 9}, {14, 16}, {30, 32}, {62, 64}}
		for shape in proportional {
			layout_sweep_shape_case("proportional", mode, shape)
		}
	}
	layout_sweep_drag_case(.Row_Heavy, 32)
	layout_sweep_drag_case(.Alternating, 32)
	for depth in ([2]int{16, 32}) {
		layout_sweep_entry_case(.Row_Heavy, depth)
	}
	layout_sweep_entry_case(.Alternating, 32)
	for width in ([2]f32{720, 520}) {
		layout_sweep_scale_case(.Row_Heavy, 32, width)
		layout_sweep_scale_case(.Alternating, 32, width)
	}
}
